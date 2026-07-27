//
//  ELKFileExporter.m
//  ELKFileSaver - v17 全功能版
//
#import "ELKFileExporter.h"
#import "ELKMenuHook.h"
#import "ELKRuntimeHelper.h"
#import <QuickLook/QuickLook.h>
#import <zlib.h>

// ── 10秒缓存 ──
static NSArray *g_cachedFiles = nil;
static NSDate *g_cacheTime = nil;
static NSUInteger g_cachedCount = 0;

// ── 文件 emoji 图标 ──
static NSString *fileIcon(NSString *name) {
    NSString *ext = [[name pathExtension] lowercaseString];
    if (ext.length == 0) return @"📎";
    if ([ext isEqualToString:@"pdf"])                         return @"📕";
    if ([ext isEqualToString:@"doc"]||[ext isEqualToString:@"docx"]) return @"📝";
    if ([ext isEqualToString:@"xls"]||[ext isEqualToString:@"xlsx"]||[ext isEqualToString:@"csv"]) return @"📊";
    if ([ext isEqualToString:@"ppt"]||[ext isEqualToString:@"pptx"]) return @"📽️";
    if ([ext isEqualToString:@"txt"]||[ext isEqualToString:@"rtf"]) return @"📄";
    if ([ext isEqualToString:@"png"]||[ext isEqualToString:@"jpg"]||[ext isEqualToString:@"jpeg"]||
        [ext isEqualToString:@"gif"]||[ext isEqualToString:@"bmp"]||[ext isEqualToString:@"heic"]||
        [ext isEqualToString:@"webp"]) return @"🖼️";
    if ([ext isEqualToString:@"mp4"]||[ext isEqualToString:@"mov"]||[ext isEqualToString:@"m4v"]) return @"🎬";
    if ([ext isEqualToString:@"mp3"]||[ext isEqualToString:@"m4a"]||[ext isEqualToString:@"wav"]||
        [ext isEqualToString:@"aac"]) return @"🎵";
    if ([ext isEqualToString:@"zip"]||[ext isEqualToString:@"rar"]||[ext isEqualToString:@"7z"]) return @"📦";
    if ([ext isEqualToString:@"dwg"]||[ext isEqualToString:@"dxf"]||[ext isEqualToString:@"dgn"]) return @"📐";
    return @"📎";
}

// ── 纯数字文件名检测 ──
static BOOL isNumericName(NSString *name) {
    NSString *base = [name stringByDeletingPathExtension];
    if (base.length == 0) return NO;
    return [base rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location == NSNotFound;
}

// ── 文件头魔数白名单 ──
static BOOL hasValidMagic(NSString *filePath) {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:filePath];
    if (!fh) return NO;
    NSData *head = [fh readDataOfLength:4];
    [fh closeFile];
    if (head.length < 4) return NO;
    const uint8_t *b = head.bytes;

    // PK     = XLSX/DOCX/PPTX/ZIP/IPA/APK
    // %%PDF   = PDF
    // D0CF11E0 = XLS/DOC (OLE2)
    // FFD8FF   = JPG
    // 89504E47 = PNG
    // 47494638 = GIF
    // 494433   = MP3 (ID3)
    // RIFF    = WAV/AVI/WEBP
    // 000001BA/000001B3 = MPG/MPEG
    // 1A45DFA3 = WebM/MKV
    // 52617221 = RAR (Rar!)
    // 377ABC   = 7z
    // 424D     = BMP
    // 66747970 = MP4/M4V (ftyp at offset 4)

    const uint8_t magic[][4] = {
        {0x50,0x4B,0x03,0x04}, // PK
        {0x25,0x50,0x44,0x46}, // %PDF
        {0xD0,0xCF,0x11,0xE0}, // OLE2
        {0xFF,0xD8,0xFF,0x00}, // JPG (check only first 3 bytes, masked)
        {0x89,0x50,0x4E,0x47}, // PNG
        {0x47,0x49,0x46,0x38}, // GIF
        {0x49,0x44,0x33,0x00}, // ID3 (MP3)
        {0x52,0x49,0x46,0x46}, // RIFF
        {0x1A,0x45,0xDF,0xA3}, // WebM
        {0x52,0x61,0x72,0x21}, // RAR
        {0x42,0x4D,0x00,0x00}, // BMP (masked)
    };
    static const int count = sizeof(magic)/sizeof(magic[0]);

    for (int i = 0; i < count; i++) {
        if (memcmp(b, magic[i], 4) == 0) return YES;
    }
    // JPG: check 3 bytes FFD8FF
    if (b[0]==0xFF && b[1]==0xD8 && b[2]==0xFF) return YES;
    // BMP: check 2 bytes 424D
    if (b[0]==0x42 && b[1]==0x4D) return YES;
    // MP3 ID3: check 3 bytes
    if (b[0]==0x49 && b[1]==0x44 && b[2]==0x33) return YES;
    // 7z: 377ABC
    if (b[0]==0x37 && b[1]==0x7A && b[2]==0xBC && b[3]==0xAF) return YES;

    // MP4/M4V: check ftyp at offset 4
    fh = [NSFileHandle fileHandleForReadingAtPath:filePath];
    if (fh) {
        NSData *head8 = [fh readDataOfLength:12];
        [fh closeFile];
        if (head8.length >= 12) {
            const uint8_t *b8 = head8.bytes;
            if (b8[4]=='f' && b8[5]=='t' && b8[6]=='y' && b8[7]=='p') return YES;
        }
    }

    return NO;
}
static BOOL shouldIncludeFile(NSString *path, unsigned long long size) {
    if (size < 100) return NO;
    NSString *name = [path lastPathComponent];
    NSString *ext  = [[name pathExtension] lowercaseString];

    // ❌ 系统临时文件
    if ([name hasPrefix:@"CFNetwork"]) return NO;
    if ([name hasPrefix:@"NSIRD"]) return NO;
    if ([name hasPrefix:@"com.apple"]) return NO;
    if ([name hasPrefix:@"."]) return NO;

    // ❌ 扩展名黑名单（只创建一次）
    static NSSet *badExts = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        badExts = [NSSet setWithObjects:
            @"tmp", @"cache", @"idx", @"lock", @"journal", @"wal", @"shm",
            @"plist", @"db", @"sqlite", @"sqlite3", @"json", @"log", nil];
    });
    if ([badExts containsObject:ext]) return NO;

    // ✅ 有扩展名且不在黑名单 → 一定是用户文件
    if (ext.length > 0) return YES;

    // 无扩展名...
    // ❌ 纯数字名 → eLink 临时中间文件
    if (isNumericName(name)) return NO;

    // ❌ 哈希名（32个十六进制字符以上）→ eLink 加密 blob
    if (name.length >= 32) {
        NSCharacterSet *hexSet = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"];
        NSString *lower = [name lowercaseString];
        if ([lower rangeOfCharacterFromSet:[hexSet invertedSet]].location == NSNotFound) return NO;
    }

    // ✅ 无扩展名、非哈希、足够大 → 可能是文档
    if (size > 200000) return YES;

    return NO;
}

// ── 扫描根目录 ──
static NSArray *scanRoots(void) {
    NSMutableArray *roots = [NSMutableArray array];
    NSString *profilesDir = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/Profiles"];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *pid in [fm contentsOfDirectoryAtPath:profilesDir error:nil]) {
        NSString *pidPath = [profilesDir stringByAppendingPathComponent:pid];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:pidPath isDirectory:&isDir] || !isDir) continue;
        for (NSString *sub in @[@"Decript"]) {
            NSString *p = [pidPath stringByAppendingPathComponent:sub];
            if ([fm fileExistsAtPath:p]) [roots addObject:p];
        }
    }
    return roots;
}

// ── 扫描所有文件 ──
static NSArray *listAllFiles(BOOL forceRefresh) {
    if (!forceRefresh && g_cachedFiles && g_cacheTime &&
        [[NSDate date] timeIntervalSinceDate:g_cacheTime] < 10.0) {
        return g_cachedFiles;
    }
    NSMutableArray *files = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *root in scanRoots()) {
        NSString *source = [root lastPathComponent];
        @try {
            NSDirectoryEnumerator *e = [fm enumeratorAtPath:root];
            if (!e) continue;
            NSString *rp;
            while ((rp = [e nextObject])) {
                @autoreleasepool {
                    NSString *fp = [root stringByAppendingPathComponent:rp];
                    NSDictionary *a = [fm attributesOfItemAtPath:fp error:nil];
                    if (!a || [a[NSFileType] isEqualToString:NSFileTypeDirectory]) continue;
                    unsigned long long sz = [a[NSFileSize] unsignedLongLongValue];
                    if (!shouldIncludeFile(fp, sz)) continue;
                    [files addObject:@{
                        @"path":   fp,
                        @"size":   @(sz),
                        @"date":   a[NSFileModificationDate] ?: [NSDate distantPast],
                        @"source": source
                    }];
                }
            }
        } @catch (...) {}
    }
    // 🔥 Decript 优先于 Files，同来源再按时间倒序
    [files sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        BOOL aDec = [a[@"source"] isEqualToString:@"Decript"];
        BOOL bDec = [b[@"source"] isEqualToString:@"Decript"];
        if (aDec && !bDec) return NSOrderedAscending;   // a(Decript) 排前面
        if (!aDec && bDec) return NSOrderedDescending;   // b(Decript) 排前面
        return [b[@"date"] compare:a[@"date"]];          // 同来源按时间倒序
    }];
    g_cachedFiles = files;
    g_cacheTime = [NSDate date];
    g_cachedCount = files.count;
    return files;
}

// ── 分类定义 ──
static NSArray *catDefs(void) {
    return @[
        @{@"title":@"全部",   @"exts":@[]},
        @{@"title":@"📄 文档", @"exts":@[@"pdf",@"doc",@"docx",@"txt",@"rtf",@"ppt",@"pptx"]},
        @{@"title":@"📊 表格", @"exts":@[@"xls",@"xlsx",@"csv"]},
        @{@"title":@"🖼️ 图片", @"exts":@[@"png",@"jpg",@"jpeg",@"gif",@"bmp",@"heic",@"webp"]},
        @{@"title":@"📦 压缩", @"exts":@[@"zip",@"rar",@"7z"]},
        @{@"title":@"📐 CAD",  @"exts":@[@"dwg",@"dxf",@"dgn"]},
    ];
}

static BOOL fileMatchesCat(NSDictionary *file, NSDictionary *cat) {
    NSArray *exts = cat[@"exts"];
    if (exts.count == 0) return YES;
    NSString *ext = [[file[@"path"] pathExtension] lowercaseString];
    return [exts containsObject:ext];
}

// ── 日期格式化 ──
static NSString *shortDate(NSDate *d) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"MM/dd HH:mm";
    return [f stringFromDate:d];
}

// ============================================================
//  文件浏览器 VC（全功能版）
// ============================================================
@interface FileBrowserVC : UIViewController <UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate, QLPreviewControllerDataSource>
@property (nonatomic, strong) NSArray *allFiles;
@property (nonatomic, strong) NSArray *filteredFiles;
@property (nonatomic, strong) NSMutableSet *selectedPaths;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UISearchBar *search;
@property (nonatomic, strong) UIScrollView *catBar;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UIToolbar *editToolbar;
@property (nonatomic, assign) NSInteger activeCat;
@property (nonatomic, assign) BOOL editMode;
@property (nonatomic, strong) NSString *searchText;
@property (nonatomic, copy)   NSString *previewPath;
@property (nonatomic, strong) NSLayoutConstraint *countBottomNormal;
@property (nonatomic, strong) NSLayoutConstraint *countBottomEdit;
@property (nonatomic, strong) UIScrollView *quickTagsBar;
@end

@implementation FileBrowserVC

- (instancetype)initWithFiles:(NSArray *)files {
    if (self = [super init]) {
        _allFiles = files;
        _filteredFiles = files;
        _selectedPaths = [NSMutableSet set];
        _activeCat = 0;
        _searchText = @"";
        _editMode = NO;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"📁 文件浏览器";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    // 左按钮：选择/取消
    [self updateLeftButton];
    // 右按钮：⚙️ 设置 + ✕ 关闭
    UIBarButtonItem *settingsBtn = [[UIBarButtonItem alloc]
        initWithTitle:@"⚙️" style:UIBarButtonItemStylePlain target:self action:@selector(openSettings)];
    UIBarButtonItem *closeBtn = [[UIBarButtonItem alloc]
        initWithTitle:@"✕" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItems = @[closeBtn, settingsBtn];

    // 搜索框
    self.search = [[UISearchBar alloc] initWithFrame:(CGRect){{0,0},{self.view.bounds.size.width,44}}];
    self.search.placeholder = @"🔍 输入文件名搜索...";
    self.search.delegate = self;
    self.search.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.search.autocorrectionType = UITextAutocorrectionTypeNo;

    // 恢复上次搜索
    NSString *lastSearch = [[NSUserDefaults standardUserDefaults] stringForKey:@"meow_search"];
    if (lastSearch.length > 0) {
        self.search.text = lastSearch;
        self.searchText = lastSearch;
    }

    // 🔍 快捷搜索标签
    self.quickTagsBar = [[UIScrollView alloc] initWithFrame:(CGRect){{0,0},{self.view.bounds.size.width,30}}];
    self.quickTagsBar.showsHorizontalScrollIndicator = NO;
    [self buildQuickTags];

    // 分类标签栏
    self.catBar = [[UIScrollView alloc] initWithFrame:(CGRect){{0,0},{self.view.bounds.size.width,38}}];
    self.catBar.showsHorizontalScrollIndicator = NO;
    self.catBar.backgroundColor = [UIColor systemBackgroundColor];
    [self buildCatButtons];

    // 表格
    self.table = [[UITableView alloc] initWithFrame:(CGRect){{0,0},{0,0}} style:UITableViewStylePlain];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.rowHeight = 60;
    [self.table registerClass:[UITableViewCell class] forCellReuseIdentifier:@"c"];

    // 长按预览
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc]
        initWithTarget:self action:@selector(handleLongPress:)];
    lp.minimumPressDuration = 0.4;
    [self.table addGestureRecognizer:lp];

    // 下拉刷新
    UIRefreshControl *rc = [[UIRefreshControl alloc] init];
    [rc addTarget:self action:@selector(onRefresh) forControlEvents:UIControlEventValueChanged];
    self.table.refreshControl = rc;

    // 加载动画
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.hidesWhenStopped = YES;

    // 底部统计
    self.countLabel = [[UILabel alloc] init];
    self.countLabel.font = [UIFont systemFontOfSize:12];
    self.countLabel.textColor = [UIColor grayColor];
    self.countLabel.textAlignment = NSTextAlignmentCenter;
    [self updateCount];

    // 多选工具栏
    self.editToolbar = [[UIToolbar alloc] init];
    UIBarButtonItem *exportBtn = [[UIBarButtonItem alloc] initWithTitle:@"导出选中 (0)"
                                                                  style:UIBarButtonItemStyleDone
                                                                 target:self action:@selector(exportSelected)];
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    self.editToolbar.items = @[flex, exportBtn];
    self.editToolbar.hidden = YES;

    // 空状态
    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.text = @"🐱 没有找到喵～\n试试换个关键词";
    self.emptyLabel.numberOfLines = 2;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.textColor = [UIColor lightGrayColor];
    self.emptyLabel.font = [UIFont systemFontOfSize:16];

    [self.view addSubview:self.search];
    [self.view addSubview:self.quickTagsBar];
    [self.view addSubview:self.catBar];
    [self.view addSubview:self.table];
    [self.view addSubview:self.countLabel];
    [self.view addSubview:self.emptyLabel];
    [self.view addSubview:self.spinner];
    [self.view addSubview:self.editToolbar];

    self.search.translatesAutoresizingMaskIntoConstraints = NO;
    self.quickTagsBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.catBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    self.countLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.editToolbar.translatesAutoresizingMaskIntoConstraints = NO;

    [NSLayoutConstraint activateConstraints:@[
        [self.search.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.search.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.search.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.quickTagsBar.topAnchor constraintEqualToAnchor:self.search.bottomAnchor constant:2],
        [self.quickTagsBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:8],
        [self.quickTagsBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-8],
        [self.quickTagsBar.heightAnchor constraintEqualToConstant:30],
        [self.catBar.topAnchor constraintEqualToAnchor:self.quickTagsBar.bottomAnchor constant:2],
        [self.catBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:8],
        [self.catBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-8],
        [self.catBar.heightAnchor constraintEqualToConstant:38],
        [self.table.topAnchor constraintEqualToAnchor:self.catBar.bottomAnchor],
        [self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.editToolbar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-44],
        [self.editToolbar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.editToolbar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.editToolbar.heightAnchor constraintEqualToConstant:44],
        [self.countLabel.topAnchor constraintEqualToAnchor:self.table.bottomAnchor],
        [self.countLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.countLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.countLabel.heightAnchor constraintEqualToConstant:26],
        [self.emptyLabel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.emptyLabel.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.spinner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
    ]];

    // 🔥 两个可切换的 countLabel 底部约束
    self.countBottomNormal = [self.countLabel.bottomAnchor
        constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-4];
    self.countBottomEdit   = [self.countLabel.bottomAnchor
        constraintEqualToAnchor:self.editToolbar.topAnchor constant:-4];
    self.countBottomNormal.active = YES;  // 初始：正常模式
    self.countBottomEdit.active = NO;

    // 应用 filter
    [self applyFilters];
}

// ── 快捷搜索标签 ──
- (void)buildQuickTags {
    [self.quickTagsBar.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    NSArray *history = [[NSUserDefaults standardUserDefaults] arrayForKey:@"meow_search_history"] ?: @[];
    if (history.count == 0) {
        self.quickTagsBar.hidden = YES;
        return;
    }
    self.quickTagsBar.hidden = NO;
    CGFloat x = 0;
    // 去最近 5 条
    NSArray *tags = history.count > 5 ? [history subarrayWithRange:NSMakeRange(0, 5)] : history;
    for (NSString *tag in tags) {
        if (tag.length == 0) continue;
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:tag forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:12];
        b.contentEdgeInsets = (UIEdgeInsets){2,8,2,8};
        b.layer.cornerRadius = 10;
        b.layer.borderWidth = 0.5;
        b.layer.borderColor = [UIColor systemGrayColor].CGColor;
        [b setTitleColor:[UIColor grayColor] forState:UIControlStateNormal];
        [b addTarget:self action:@selector(onQuickTag:) forControlEvents:UIControlEventTouchUpInside];
        [b sizeToFit];
        b.frame = (CGRect){{x, 2},{b.bounds.size.width, 26}};
        x += b.bounds.size.width + 6;
        [self.quickTagsBar addSubview:b];
    }
    self.quickTagsBar.contentSize = (CGSize){x + 8, 30};
}

- (void)onQuickTag:(UIButton *)sender {
    NSString *tag = [sender titleForState:UIControlStateNormal];
    self.search.text = tag;
    self.searchText = tag;
    [self applyFilters];
    [self.search resignFirstResponder];
}

// ── 分类按钮 ──
- (void)buildCatButtons {
    [self.catBar.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    NSArray *cats = catDefs();
    CGFloat x = 0;
    for (NSInteger i = 0; i < (NSInteger)cats.count; i++) {
        NSString *title = cats[i][@"title"];
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:title forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:13];
        b.tag = i;
        [b addTarget:self action:@selector(onCatTap:) forControlEvents:UIControlEventTouchUpInside];
        [b sizeToFit];
        b.frame = (CGRect){{x, 4},{b.bounds.size.width + 16, 30}};
        b.layer.cornerRadius = 15;
        b.layer.borderWidth = 1;
        b.layer.borderColor = [UIColor systemBlueColor].CGColor;
        b.layer.backgroundColor = (i == self.activeCat) ? [UIColor systemBlueColor].CGColor : [UIColor clearColor].CGColor;
        [b setTitleColor:(i == self.activeCat) ? [UIColor whiteColor] : [UIColor systemBlueColor] forState:UIControlStateNormal];
        x += b.bounds.size.width + 8;
        [self.catBar addSubview:b];
    }
    self.catBar.contentSize = (CGSize){x + 8, 38};
}

- (void)onCatTap:(UIButton *)sender {
    self.activeCat = sender.tag;
    [self buildCatButtons];
    [self applyFilters];
}

// ── 过滤逻辑 ──
- (void)applyFilters {
    NSArray *result = self.allFiles;
    NSDictionary *cat = catDefs()[self.activeCat];

    if ([cat[@"exts"] count] > 0) {
        result = [result filteredArrayUsingPredicate:
            [NSPredicate predicateWithBlock:^BOOL(NSDictionary *d, id _) {
                return fileMatchesCat(d, cat);
            }]];
    }

    if (self.searchText.length > 0) {
        NSString *lower = [self.searchText lowercaseString];
        result = [result filteredArrayUsingPredicate:
            [NSPredicate predicateWithBlock:^BOOL(NSDictionary *d, id _) {
                return [[d[@"path"] lastPathComponent].lowercaseString containsString:lower];
            }]];
    }

    self.filteredFiles = result;
    [self.table reloadData];
    [self updateCount];
}

// ── Search ──
- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text {
    self.searchText = text;
    [[NSUserDefaults standardUserDefaults] setObject:text forKey:@"meow_search"];
    [self applyFilters];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)bar {
    [bar resignFirstResponder];
    // 保存到搜索历史
    if (self.searchText.length > 0) {
        NSMutableArray *h = [[[NSUserDefaults standardUserDefaults] arrayForKey:@"meow_search_history"] mutableCopy] ?: [NSMutableArray array];
        [h removeObject:self.searchText];
        [h insertObject:self.searchText atIndex:0];
        if (h.count > 20) h = [[h subarrayWithRange:NSMakeRange(0, 20)] mutableCopy];
        [[NSUserDefaults standardUserDefaults] setObject:h forKey:@"meow_search_history"];
        [self buildQuickTags];
    }

}

// ── 下拉刷新 ──
- (void)onRefresh {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *fresh = listAllFiles(YES);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.allFiles = fresh;
            [self applyFilters];
            [self.table.refreshControl endRefreshing];
        });
    });
}

// ── 长按预览 ──
- (void)handleLongPress:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;
    CGPoint p = [gr locationInView:self.table];
    NSIndexPath *ip = [self.table indexPathForRowAtPoint:p];
    if (!ip) return;
    NSDictionary *d = self.filteredFiles[ip.row];
    NSString *path = d[@"path"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return;

    // 临时保存路径供 QLPreviewItem 使用
    self.previewPath = path;
    QLPreviewController *ql = [[QLPreviewController alloc] init];
    ql.dataSource = self;
    ql.currentPreviewItemIndex = 0;
    [self presentViewController:ql animated:YES completion:nil];
}

- (NSInteger)numberOfPreviewItemsInPreviewController:(QLPreviewController *)c {
    return 1;
}

- (id<QLPreviewItem>)previewController:(QLPreviewController *)c previewItemAtIndex:(NSInteger)i {
    return [NSURL fileURLWithPath:self.previewPath];
}

// ── 多选 ──
- (void)updateLeftButton {
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:self.editMode ? @"取消" : @"选择"
        style:UIBarButtonItemStylePlain
        target:self action:@selector(toggleEditMode)];
}

- (void)toggleEditMode {
    self.editMode = !self.editMode;
    [self.selectedPaths removeAllObjects];
    self.editToolbar.hidden = !self.editMode;

    // 🔥 只切换约束 active，不碰视图层级
    self.countBottomNormal.active = !self.editMode;
    self.countBottomEdit.active   = self.editMode;

    [self updateLeftButton];
    [self updateCount];
    [self.table reloadData];
}

- (void)exportSelected {
    NSArray *paths = [self.selectedPaths allObjects];
    if (paths.count == 0) return;
    if (paths.count == 1) {
        [self dismissViewControllerAnimated:YES completion:^{
            [ELKFileExporter shareFileAtPath:paths.firstObject];
        }];
        return;
    }

    // 多文件 → 弹出打包选择
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"导出 %lu 个文件", (unsigned long)paths.count]
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];

    [sheet addAction:[UIAlertAction actionWithTitle:@"📦 打包为 ZIP"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *_) {
            [self dismissViewControllerAnimated:YES completion:^{
                [ELKFileExporter createAndShareZip:paths];
            }];
        }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"📄 分别导出"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *_) {
            [self dismissViewControllerAnimated:YES completion:^{
                [ELKFileExporter shareFilesAtPaths:paths];
            }];
        }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)updateCount {
    if (self.editMode) {
        self.countLabel.text = [NSString stringWithFormat:@"已选 %lu / %lu 个文件",
            (unsigned long)self.selectedPaths.count, (unsigned long)self.filteredFiles.count];
        UIBarButtonItem *btn = self.editToolbar.items.lastObject;
        btn.title = [NSString stringWithFormat:@"导出选中 (%lu)", (unsigned long)self.selectedPaths.count];
    } else {
        self.countLabel.text = [NSString stringWithFormat:@"共 %lu 个文件", (unsigned long)self.filteredFiles.count];
    }
    self.emptyLabel.hidden = (self.filteredFiles.count > 0);
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)openSettings {
    [ELKFileExporter presentSettings];
}

// ── Table ──
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    return self.filteredFiles.count;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"c" forIndexPath:ip];
    NSDictionary *d = self.filteredFiles[ip.row];
    NSString *name = [[d[@"path"] lastPathComponent] copy];
    unsigned long long sz = [d[@"size"] unsignedLongLongValue];
    NSString *source = d[@"source"];
    NSDate *date = d[@"date"];

    // 🔥 卡片风格：浅灰背景 + 圆角 + 内边距
    c.backgroundColor = [UIColor clearColor];
    UIView *card = [[UIView alloc] initWithFrame:(CGRect){{8,3},{tv.bounds.size.width-16,54}}];
    card.backgroundColor = [[UIColor systemGrayColor] colorWithAlphaComponent:0.06];
    card.layer.cornerRadius = 8;
    card.tag = 999;
    // 清理旧卡片
    for (UIView *sv in c.contentView.subviews) {
        if (sv.tag == 999 || sv.tag == 998) [sv removeFromSuperview];
    }
    [c.contentView addSubview:card];

    BOOL exported = [ELKFileExporter isFileExported:d[@"path"]];
    UILabel *titleLabel = [[UILabel alloc] initWithFrame:(CGRect){{12,8},{card.bounds.size.width-40,20}}];
    titleLabel.text = [NSString stringWithFormat:@"%@%@ %@", exported ? @"✅ " : @"", fileIcon(name), name];
    titleLabel.font = [UIFont systemFontOfSize:15];
    titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    titleLabel.tag = 998;
    [card addSubview:titleLabel];

    NSString *sizeStr;
    if (sz > 1048576)      sizeStr = [NSString stringWithFormat:@"%.1f MB", sz/1048576.0];
    else if (sz > 1024)    sizeStr = [NSString stringWithFormat:@"%llu KB", sz/1024];
    else                   sizeStr = [NSString stringWithFormat:@"%llu B", sz];

    UILabel *subLabel = [[UILabel alloc] initWithFrame:(CGRect){{12,30},{card.bounds.size.width-40,16}}];
    subLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@", sizeStr, source, shortDate(date)];
    subLabel.font = [UIFont systemFontOfSize:12];
    subLabel.textColor = [UIColor grayColor];
    subLabel.tag = 998;
    [card addSubview:subLabel];

    // 多选模式
    if (self.editMode) {
        BOOL sel = [self.selectedPaths containsObject:d[@"path"]];
        c.accessoryType = sel ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    } else {
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }

    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *d = self.filteredFiles[ip.row];
    NSString *path = d[@"path"];

    if (self.editMode) {
        if ([self.selectedPaths containsObject:path]) {
            [self.selectedPaths removeObject:path];
        } else {
            [self.selectedPaths addObject:path];
        }
        [self.table reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
        [self updateCount];
    } else {
        [self dismissViewControllerAnimated:YES completion:^{
            [ELKFileExporter shareFileAtPath:path];
        }];
    }
}

@end

// ============================================================
//  水印候选列表 VC
// ============================================================
@interface WatermarkCandidateVC : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) NSArray *candidates;
@property (nonatomic, strong) UITableView *table;
@end

@implementation WatermarkCandidateVC

- (instancetype)initWithCandidates:(NSArray *)candidates {
    if (self = [super init]) {
        _candidates = candidates;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"🕵️ 候选水印视图";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"✕" style:UIBarButtonItemStylePlain target:self action:@selector(close)];

    self.table = [[UITableView alloc] initWithFrame:(CGRect){{0,0},{0,0}} style:UITableViewStylePlain];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.rowHeight = 90;
    [self.table registerClass:[UITableViewCell class] forCellReuseIdentifier:@"c"];
    [self.view addSubview:self.table];

    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.table.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    return self.candidates.count;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"c" forIndexPath:ip];
    NSDictionary *d = self.candidates[ip.row];

    // 清理旧 subviews
    for (UIView *sv in c.contentView.subviews) {
        if ([sv isKindOfClass:[UIButton class]] || sv.tag == 999) [sv removeFromSuperview];
    }

    NSString *cn = d[@"className"];
    CGFloat fw = [d[@"frameW"] floatValue];
    CGFloat fh = [d[@"frameH"] floatValue];
    float alpha = [d[@"alpha"] floatValue];

    c.textLabel.text = cn;
    c.textLabel.font = [UIFont boldSystemFontOfSize:15];
    c.textLabel.numberOfLines = 1;

    c.detailTextLabel.text = [NSString stringWithFormat:@"%.0f×%.0f  alpha=%.2f", fw, fh, alpha];
    c.detailTextLabel.textColor = [UIColor grayColor];
    c.detailTextLabel.font = [UIFont systemFontOfSize:12];

    // 检查是否已标记
    BOOL alreadySaved = [[ELKMenuHook savedWatermarkClasses] containsObject:cn];

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:alreadySaved ? @"✅ 已标记" : @"👆 标记为水印" forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:14];
    btn.tag = ip.row;
    btn.enabled = !alreadySaved;
    [btn addTarget:self action:@selector(onMark:) forControlEvents:UIControlEventTouchUpInside];
    [btn sizeToFit];
    btn.frame = (CGRect){{c.contentView.bounds.size.width - btn.bounds.size.width - 20,
                           (90 - btn.bounds.size.height) / 2},
                          btn.bounds.size};
    btn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    btn.tag = 999;
    [c.contentView addSubview:btn];

    c.accessoryType = alreadySaved ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;

    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    [self onMarkAtIndex:ip.row];
}

- (void)onMark:(UIButton *)sender {
    [self onMarkAtIndex:sender.tag];
}

- (void)onMarkAtIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)self.candidates.count) return;
    NSString *cn = self.candidates[idx][@"className"];

    // 保存规则
    [ELKMenuHook addWatermarkClass:cn];

    // 如果水印开关开着，立即隐藏
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"meow_watermark_hidden"]) {
        [ELKMenuHook hideWatermarksByClassName:cn];
    }

    // 刷新列表
    [self.table reloadData];
}

@end

// ============================================================
//  设置页 VC
// ============================================================
@interface SettingsVC : UIViewController
@end

@implementation SettingsVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"⚙️ 喵喵设置";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"✕" style:UIBarButtonItemStylePlain target:self action:@selector(close)];

    CGFloat w = self.view.bounds.size.width;
    CGFloat ch = 16;
    CGFloat cw = w - 32;
    CGFloat y = 20;

    // ── 卡片1: 水印设置 ──
    UIView *c1 = [self makeCard:(CGRect){{16,y},{cw,0}}];
    UILabel *t1 = [self makeCardTitle:@"🔒 水印设置" at:(CGPoint){16,12} in:c1];
    y = 34;

    UILabel *wmLbl = [self makeLabel:@"去水印" at:(CGPoint){16,y} w:140 in:c1];
    UISwitch *sw = [[UISwitch alloc] initWithFrame:(CGRect){{cw-67, y-3},{0,0}}];
    sw.on = [[NSUserDefaults standardUserDefaults] boolForKey:@"meow_watermark_hidden"];
    [sw addTarget:self action:@selector(onWatermarkToggle:) forControlEvents:UIControlEventValueChanged];
    [c1 addSubview:sw];
    y += 34;

    NSArray *saved = [ELKMenuHook savedWatermarkClasses];
    UILabel *savedLbl = [self makeLabel:saved.count > 0
        ? [NSString stringWithFormat:@"已标记: %@", [saved componentsJoinedByString:@", "]]
        : @"尚未标记水印视图"
        at:(CGPoint){16,y} w:cw-32 in:c1];
    savedLbl.font = [UIFont systemFontOfSize:11];
    savedLbl.textColor = [UIColor grayColor];
    savedLbl.numberOfLines = 2;
    y += [savedLbl sizeThatFits:(CGSize){cw-32, 999}].height + 16;

    c1.frame = (CGRect){{16,20},{cw,y}};
    [self.view addSubview:c1];

    // ── 卡片2: 水印标记 ──
    CGFloat y2 = CGRectGetMaxY(c1.frame) + 20;
    UIView *c2 = [self makeCard:(CGRect){{16,y2},{cw,0}}];
    UILabel *t2 = [self makeCardTitle:@"🕵️ 水印标记" at:(CGPoint){16,12} in:c2];
    CGFloat iy = 34;

    UIButton *markBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    markBtn.frame = (CGRect){{12, iy},{cw-24, 42}};
    [markBtn setTitle:@"  🕵️ 标记当前页面水印 →" forState:UIControlStateNormal];
    markBtn.titleLabel.font = [UIFont systemFontOfSize:14];
    markBtn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    markBtn.backgroundColor = [[UIColor systemBlueColor] colorWithAlphaComponent:0.08];
    markBtn.layer.cornerRadius = 8;
    [markBtn addTarget:self action:@selector(openWatermarkMarker) forControlEvents:UIControlEventTouchUpInside];
    [c2 addSubview:markBtn];
    iy += 52;

    c2.frame = (CGRect){{16,y2},{cw,iy}};
    [self.view addSubview:c2];

    // ── 卡片3: 关于 ──
    CGFloat y3 = CGRectGetMaxY(c2.frame) + 20;
    UIView *c3 = [self makeCard:(CGRect){{16,y3},{cw,0}}];
    UILabel *t3 = [self makeCardTitle:@"💡 关于" at:(CGPoint){16,12} in:c3];
    CGFloat ay = 34;
    UILabel *info = [self makeLabel:[NSString stringWithFormat:@"🐱 喵喵插件  v" MY_VERSION "\n南网 eLink 文件助手\n长按标题 1.5 秒激活工具箱"]
        at:(CGPoint){16,ay} w:cw-32 in:c3];
    info.font = [UIFont systemFontOfSize:13];
    info.textColor = [UIColor grayColor];
    info.numberOfLines = 3;
    ay += [info sizeThatFits:(CGSize){cw-32, 999}].height + 16;
    c3.frame = (CGRect){{16,y3},{cw,ay}};
    [self.view addSubview:c3];
}

// ── 工具辅助方法 ──
- (UIView *)makeCard:(CGRect)frame {
    UIView *v = [[UIView alloc] initWithFrame:frame];
    v.backgroundColor = [UIColor systemBackgroundColor];
    v.layer.cornerRadius = 12;
    v.layer.borderWidth = 0.5;
    v.layer.borderColor = [[UIColor systemGrayColor] colorWithAlphaComponent:0.15].CGColor;
    return v;
}
- (UILabel *)makeCardTitle:(NSString *)text at:(CGPoint)pos in:(UIView *)parent {
    UILabel *l = [[UILabel alloc] initWithFrame:(CGRect){pos,{parent.bounds.size.width-32,20}}];
    l.text = text;
    l.font = [UIFont boldSystemFontOfSize:14];
    l.textColor = [UIColor systemBlueColor];
    [parent addSubview:l];
    return l;
}
- (UILabel *)makeLabel:(NSString *)text at:(CGPoint)pos w:(CGFloat)w in:(UIView *)parent {
    UILabel *l = [[UILabel alloc] initWithFrame:(CGRect){pos,{w,18}}];
    l.text = text;
    l.font = [UIFont systemFontOfSize:14];
    [parent addSubview:l];
    return l;
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)onWatermarkToggle:(UISwitch *)sw {
    [[NSUserDefaults standardUserDefaults] setBool:sw.on forKey:@"meow_watermark_hidden"];
    if (sw.on) {
        [ELKMenuHook hideWatermarksIfEnabled];
    } else {
        [ELKMenuHook showAllWatermarks];
    }
}

- (void)openWatermarkMarker {
    // 🔥 先关闭设置页和文件浏览器，回到聊天页面（水印在此可见），再扫描
    UIViewController *fileBrowserNav = self.presentingViewController;
    [self dismissViewControllerAnimated:YES completion:^{
        [fileBrowserNav dismissViewControllerAnimated:NO completion:^{
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                UIViewController *top = [ELKRuntimeHelper topViewController];
                NSArray *candidates = [ELKMenuHook scanCandidateWatermarkViews];
                WatermarkCandidateVC *vc = [[WatermarkCandidateVC alloc] initWithCandidates:candidates];
                UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
                nav.modalPresentationStyle = UIModalPresentationFullScreen;
                [top presentViewController:nav animated:YES completion:nil];
            });
        }];
    }];
}

@end

// ============================================================
//  ZIP 创建（存不压，用 libz 的 crc32）
// ============================================================
static uint32_t dosDateTime(void) {
    time_t t = time(NULL);
    struct tm *g = gmtime(&t);
    uint16_t d = (uint16_t)(((g->tm_year - 80) << 9) | ((g->tm_mon + 1) << 5) | g->tm_mday);
    uint16_t ti = (uint16_t)((g->tm_hour << 11) | (g->tm_min << 5) | (g->tm_sec / 2));
    return ((uint32_t)d << 16) | ti;
}

static NSString *createZipAtPath(NSString *zipPath, NSArray *srcPaths) {
    FILE *fp = fopen([zipPath UTF8String], "wb");
    if (!fp) return nil;

    NSMutableArray *entries = [NSMutableArray array];
    uint32_t offset = 0;

    for (NSString *srcPath in srcPaths) {
        // 分块 CRC32（64KB 一块，不整文件加载内存）
        NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:srcPath];
        if (!fh) continue;
        uLong crcVal = crc32(0, NULL, 0);
        unsigned long long fileSz = 0;
        while (1) {
            NSData *chunk = [fh readDataOfLength:65536];
            if (chunk.length == 0) break;
            crcVal = crc32(crcVal, chunk.bytes, (uInt)chunk.length);
            fileSz += chunk.length;
        }
        [fh closeFile];
        if (fileSz == 0 || fileSz > 0x7FFFFFFF) continue;
        uint32_t crc  = (uint32_t)crcVal;
        uint32_t sz   = (uint32_t)fileSz;
        const char *fn = [[srcPath lastPathComponent] UTF8String];
        uint16_t fnLen = (uint16_t)strlen(fn);
        uint32_t dt    = dosDateTime();

        // ── Local File Header ──
        uint32_t sig = 0x04034b50;
        fwrite(&sig,    4, 1, fp);   // signature
        fwrite("\x14\x00",2,1,fp);   // version needed (20)
        uint16_t lhFlags = 0x0800;    // flags: bit11=UTF-8 filename
        fwrite(&lhFlags, 2, 1, fp);
        uint16_t lhMethod = 0;        // method (0=store)
        fwrite(&lhMethod, 2, 1, fp);
        fwrite(&dt,     4, 1, fp);   // dos date/time
        fwrite(&crc,    4, 1, fp);   // crc32
        fwrite(&sz,     4, 1, fp);   // compressed size
        fwrite(&sz,     4, 1, fp);   // uncompressed size
        fwrite(&fnLen,  2, 1, fp);   // filename length
        fwrite("\x00\x00",2,1,fp);   // extra length
        fwrite(fn, 1, fnLen, fp);    // filename

        uint32_t headerBytes = 30 + fnLen;

        [entries addObject:@{
            @"off": @(offset), @"fn": [srcPath lastPathComponent],
            @"fnLen": @(fnLen), @"crc": @(crc), @"sz": @(sz), @"dt": @(dt)
        }];

        // ── File data（分块写入，不整文件进内存） ──
        NSFileHandle *fhw = [NSFileHandle fileHandleForReadingAtPath:srcPath];
        while (fhw) {
            NSData *chunk = [fhw readDataOfLength:65536];
            if (chunk.length == 0) break;
            fwrite(chunk.bytes, 1, chunk.length, fp);
        }
        [fhw closeFile];
        offset += headerBytes + sz;
    }

    // ── Central Directory ──
    uint32_t cdOff = offset;
    for (NSDictionary *e in entries) {
        uint32_t lhOff = [e[@"off"] unsignedIntValue];
        uint32_t crc   = [e[@"crc"] unsignedIntValue];
        uint32_t sz    = [e[@"sz"] unsignedIntValue];
        uint32_t dt    = [e[@"dt"] unsignedIntValue];
        uint16_t fnLen = [e[@"fnLen"] unsignedShortValue];
        const char *fn = [e[@"fn"] UTF8String];

        fwrite("\x50\x4b\x01\x02",4,1,fp);
        fwrite("\x14\x00\x14\x00",4,1,fp);
        uint32_t cdFlagsAndMethod = 0x00000800;  // flags=0x0800(UTF8)+method=0
        fwrite(&cdFlagsAndMethod, 4, 1, fp);
        fwrite(&dt,   4, 1, fp);
        fwrite(&crc,  4, 1, fp);
        fwrite(&sz,   4, 1, fp);
        fwrite(&sz,   4, 1, fp);
        fwrite(&fnLen,2, 1, fp);
        fwrite("\x00\x00\x00\x00\x00\x00",6,1,fp);  // extraLen+commentLen+diskStart
        fwrite("\x00\x00\x00\x00\x00\x00",6,1,fp);  // internal(2)+external(4)
        fwrite(&lhOff,4, 1, fp);
        fwrite(fn, 1, fnLen, fp);
        offset += 46 + fnLen;
    }
    uint32_t cdSize = offset - cdOff;

    // ── EOCD ──
    uint16_t count = (uint16_t)entries.count;
    fwrite("\x50\x4b\x05\x06",4,1,fp);
    fwrite("\x00\x00\x00\x00",4,1,fp);
    fwrite(&count,   2, 1, fp);
    fwrite(&count,   2, 1, fp);
    fwrite(&cdSize,  4, 1, fp);
    fwrite(&cdOff,   4, 1, fp);
    fwrite("\x00\x00",2, 1, fp);

    fclose(fp);
    NSLog(@"[喵喵] 📦 ZIP: %u files, %u bytes", count, offset + 22);
    return zipPath;
}

// ============================================================
//  导出历史（已导出文件 ✅ 标记）
// ============================================================
static NSSet *loadExportedSet(void) {
    NSArray *a = [[NSUserDefaults standardUserDefaults] arrayForKey:@"meow_exported"];
    return a ? [NSSet setWithArray:a] : [NSSet set];
}
static void saveExportedFile(NSString *path) {
    NSMutableArray *a = [[loadExportedSet() allObjects] mutableCopy];
    [a addObject:path];
    if (a.count > 100) a = [[a subarrayWithRange:NSMakeRange(0, 100)] mutableCopy];
    [[NSUserDefaults standardUserDefaults] setObject:a forKey:@"meow_exported"];
}
static BOOL isExported(NSString *path) {
    return [loadExportedSet() containsObject:path];
}

// ============================================================
@implementation ELKFileExporter

+ (void)markFileExported:(NSString *)path { saveExportedFile(path); }

+ (BOOL)isFileExported:(NSString *)path { return isExported(path); }

+ (void)shareLatestFile {
    // 取 Decript 里最近修改的文件直接导出
    NSArray *roots = scanRoots();
    NSString *best = nil;
    NSDate *bestDate = nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *root in roots) {
        @try {
            NSDirectoryEnumerator *e = [fm enumeratorAtPath:root];
            if (!e) continue;
            NSString *rp;
            while ((rp = [e nextObject])) {
                @autoreleasepool {
                    NSString *fp = [root stringByAppendingPathComponent:rp];
                    NSDictionary *a = [fm attributesOfItemAtPath:fp error:nil];
                    if (!a || [a[NSFileType] isEqualToString:NSFileTypeDirectory]) continue;
                    unsigned long long sz = [a[NSFileSize] unsignedLongLongValue];
                    if (!shouldIncludeFile(fp, sz)) continue;
                    NSDate *mod = a[NSFileModificationDate];
                    if (!best || [mod compare:bestDate] == NSOrderedDescending) {
                        best = fp; bestDate = mod;
                    }
                }
            }
        } @catch (...) {}
    }
    if (best) {
        saveExportedFile(best);
        [self shareFileAtPath:best];
    } else {
        [self showAlertWithTitle:@"未找到文件" message:@"Decript 目录中没有可导出的文件。"];
    }
}

+ (void)preloadFileList {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        listAllFiles(NO);
    });
}

+ (NSUInteger)cachedFileCount {
    return g_cachedCount;
}

+ (void)presentSettings {
    dispatch_async(dispatch_get_main_queue(), ^{
        SettingsVC *vc = [[SettingsVC alloc] init];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        nav.modalPresentationStyle = UIModalPresentationFullScreen;
        UIViewController *top = [ELKRuntimeHelper topViewController];
        if (top) [top presentViewController:nav animated:YES completion:nil];
    });
}

+ (void)presentWatermarkMarker:(UIViewController *)top candidates:(NSArray *)candidates {
    dispatch_async(dispatch_get_main_queue(), ^{
        WatermarkCandidateVC *vc = [[WatermarkCandidateVC alloc] initWithCandidates:candidates];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        nav.modalPresentationStyle = UIModalPresentationFullScreen;
        [top presentViewController:nav animated:YES completion:nil];
    });
}

+ (void)presentFileBrowser {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *files = listAllFiles(NO);
        dispatch_async(dispatch_get_main_queue(), ^{
            FileBrowserVC *vc = [[FileBrowserVC alloc] initWithFiles:files];
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
            nav.modalPresentationStyle = UIModalPresentationFullScreen;
            UIViewController *top = [ELKRuntimeHelper topViewController];
            if (top) [top presentViewController:nav animated:YES completion:nil];
        });
    });
}

+ (void)shareFileAtPath:(NSString *)filePath {
    // 🔥 导出前验证：文件存在 + 有内容 + 文档签名正确
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:filePath error:nil];
    unsigned long long sz = [attr[NSFileSize] unsignedLongLongValue];
    if (!attr || sz < 100) {
        NSLog(@"[喵喵] ❌ 导出失败: 文件不存在 — %@", [filePath lastPathComponent]);
        [self showAlertWithTitle:@"文件不可用" message:@"文件可能已被清理。\n请关闭后重新打开文件浏览器。"];
        return;
    }
    if (!hasValidMagic(filePath)) {
        NSLog(@"[喵喵] ❌ 拦截: 文件非文档格式 — %@", [filePath lastPathComponent]);
        [self showAlertWithTitle:@"无法导出此文件" message:@"文件为加密格式或不受支持的类型。\n\n提示：请仅从 Decript 目录导出已解密的文件。"];
        return;
    }
    // 🔥 标记为已导出
    saveExportedFile(filePath);

    NSURL *url = [NSURL fileURLWithPath:filePath];
    UIActivityViewController *s = [[UIActivityViewController alloc]
        initWithActivityItems:@[url] applicationActivities:nil];
    UIViewController *vc = [ELKRuntimeHelper topViewController];
    if (!vc) return;
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad && s.popoverPresentationController) {
        s.popoverPresentationController.sourceView = vc.view;
        s.popoverPresentationController.sourceRect = (CGRect){{vc.view.bounds.size.width/2,vc.view.bounds.size.height/2},{0,0}};
        s.popoverPresentationController.permittedArrowDirections = 0;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [vc presentViewController:s animated:YES completion:nil];
    });
}

+ (void)createAndShareZip:(NSArray *)paths {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDateFormatter *f = [[NSDateFormatter alloc] init];
        f.dateFormat = @"MMdd_HHmmss";
        NSString *name = [NSString stringWithFormat:@"喵喵导出_%@.zip", [f stringFromDate:[NSDate date]]];
        NSString *zipPath = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
        [[NSFileManager defaultManager] removeItemAtPath:zipPath error:nil];

        NSString *created = createZipAtPath(zipPath, paths);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (created) {
                [ELKFileExporter shareFileAtPath:created];
            } else {
                [ELKFileExporter showAlertWithTitle:@"ZIP 创建失败" message:@"无法打包文件。"];
            }
        });
    });
}

+ (void)shareFilesAtPaths:(NSArray *)paths {
    NSMutableArray *urls = [NSMutableArray array];
    for (NSString *p in paths) {
        [urls addObject:[NSURL fileURLWithPath:p]];
    }
    UIActivityViewController *s = [[UIActivityViewController alloc]
        initWithActivityItems:urls applicationActivities:nil];
    UIViewController *vc = [ELKRuntimeHelper topViewController];
    if (!vc) return;
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad && s.popoverPresentationController) {
        s.popoverPresentationController.sourceView = vc.view;
        s.popoverPresentationController.sourceRect = (CGRect){{vc.view.bounds.size.width/2,vc.view.bounds.size.height/2},{0,0}};
        s.popoverPresentationController.permittedArrowDirections = 0;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [vc presentViewController:s animated:YES completion:nil];
    });
}

+ (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *vc = [ELKRuntimeHelper topViewController];
        if (!vc) return;
        UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:a animated:YES completion:nil];
    });
}

@end
