//
//  TrindadeGuestReset.m
//  TrindadeIOS - função de reset de conta convidado (Free Fire iOS)
//  Compilar com Theos ou clang para arm64/arm64e (iOS).
//

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <Foundation/Foundation.h>
#import <Security/Security.h>

static NSString * const kTrindadeTag = @"[TrindadeIOS][GuestReset]";
static UIWindow *trindadeButtonWindow(void);
static void trindadeShowPanel(void);

#pragma mark - Keychain wipe (app scope)

static void TrindadeWipeKeychain(void) {
    NSArray *secs = @[
        (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecClassInternetPassword,
        (__bridge id)kSecClassCertificate,
        (__bridge id)kSecClassKey,
        (__bridge id)kSecClassIdentity
    ];
    for (id sec in secs) {
        NSMutableDictionary *q = [@{ (__bridge id)kSecClass: sec } mutableCopy];
        OSStatus st = SecItemDelete((__bridge CFDictionaryRef)q);
        NSLog(@"%@ keychain delete class=%@ status=%d", kTrindadeTag, sec, (int)st);
    }
}

#pragma mark - File helpers

static void TrindadeRemoveItemAtPath(NSString *path) {
    if (!path.length) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if ([fm fileExistsAtPath:path isDirectory:&isDir]) {
        NSError *err = nil;
        BOOL ok = [fm removeItemAtPath:path error:&err];
        NSLog(@"%@ remove %@ dir=%d ok=%d err=%@", kTrindadeTag, path, isDir, ok, err.localizedDescription);
    }
}

static void TrindadeWipeGuestFiles(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *roots = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSArray *libs  = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES);
    NSArray *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSArray *tmps = @[NSTemporaryDirectory()];

    NSMutableArray *scanRoots = [NSMutableArray array];
    [scanRoots addObjectsFromArray:roots];
    [scanRoots addObjectsFromArray:libs];
    [scanRoots addObjectsFromArray:caches];
    [scanRoots addObjectsFromArray:tmps];

    // Alvos exatos comuns (Free Fire / Unity / SDKs de login)
    NSArray *exactNames = @[
        @"guest.dat", @"guest.info", @"guest.json", @"guest.txt",
        @"Guest.dat", @"Guest.info", @"Guest.json",
        @"visitor.dat", @"visitor.json",
        @"account.dat", @"account.json", @"account.info",
        @"login.dat", @"login.json", @"login.info",
        @"auth.dat", @"auth.json",
        @"user.dat", @"user.json",
        @"PlayerPrefs", @"playerprefs.dat",
        @"com.garena.msdk.token.dat",
        @"com.garena.sdk.token.dat"
    ];

    for (NSString *root in scanRoots) {
        for (NSString *name in exactNames) {
            TrindadeRemoveItemAtPath([root stringByAppendingPathComponent:name]);
        }
    }

    // Varredura rasa por nomes que contenham guest/visitor/convidado dentro de Documents/Library
    NSArray *keywords = @[@"guest", @"visitor", @"convidado", @"account_login", @"msdk_guest", @"garena_guest"];
    for (NSString *root in @[roots.firstObject ?: @"", libs.firstObject ?: @""]) {
        if (root.length == 0) continue;
        NSDirectoryEnumerator *en = [fm enumeratorAtPath:root];
        NSString *rel;
        NSUInteger seen = 0;
        while ((rel = [en nextObject]) && seen < 600) {
            seen++;
            NSString *low = rel.lowercaseString;
            BOOL hit = NO;
            for (NSString *kw in keywords) {
                if ([low containsString:kw]) { hit = YES; break; }
            }
            if (hit) {
                TrindadeRemoveItemAtPath([root stringByAppendingPathComponent:rel]);
                [en skipDescendants];
            }
        }
    }

    // Preferences plists dentro de Library/Preferences que carregam estado de guest
    NSString *lib = libs.firstObject;
    if (lib.length) {
        NSString *prefsDir = [lib stringByAppendingPathComponent:@"Preferences"];
        NSArray *prefFiles = [fm contentsOfDirectoryAtPath:prefsDir error:nil] ?: @[];
        for (NSString *f in prefFiles) {
            NSString *low = f.lowercaseString;
            if ([low containsString:@"guest"] || [low containsString:@"visitor"] || [low containsString:@"convidado"]) {
                TrindadeRemoveItemAtPath([prefsDir stringByAppendingPathComponent:f]);
            }
        }
    }

    // Caches padrão de webview / sdk
    NSString *cache = caches.firstObject;
    if (cache.length) {
        NSArray *cacheNames = @[@"com.apple.WebKit.Networking", @"WebKit", @"NSURLCache", @"Cookies"];
        for (NSString *n in cacheNames) {
            TrindadeRemoveItemAtPath([cache stringByAppendingPathComponent:n]);
        }
    }
}

#pragma mark - NSUserDefaults wipe (guest keys)

static void TrindadeWipeGuestDefaults(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSDictionary *all = [ud dictionaryRepresentation];
    NSArray *keys = all.allKeys;

    NSArray *patterns = @[
        @"guest", @"visitor", @"convidado", @"is_guest", @"isguest",
        @"guest_uid", @"guest_id", @"guestid", @"guest_token", @"guest_account",
        @"msdk_guest", @"garena_guest", @"account_type", @"login_type",
        @"current_uid", @"currentuid", @"last_uid", @"last_login_type",
        @"player_id", @"playerid", @"openid", @"open_id", @"access_token",
        @"refresh_token", @"sdk_token", @"auth_token", @"session_token"
    ];

    NSMutableArray *toRemove = [NSMutableArray array];
    for (NSString *k in keys) {
        NSString *low = k.lowercaseString;
        for (NSString *p in patterns) {
            if ([low containsString:p]) {
                [toRemove addObject:k];
                break;
            }
        }
    }

    for (NSString *k in toRemove) {
        [ud removeObjectForKey:k];
        NSLog(@"%@ NSUserDefaults remove key=%@", kTrindadeTag, k);
    }

    // Também limpa o domínio inteiro do bundle atual (reset completo de prefs do app)
    NSString *bundleId = [[NSBundle mainBundle] bundleIdentifier];
    if (bundleId.length) {
        [ud removePersistentDomainForName:bundleId];
        NSLog(@"%@ NSUserDefaults removePersistentDomainForName=%@", kTrindadeTag, bundleId);
    }

    [ud synchronize];

    // Arquivo plist de prefs no disco (garantia extra)
    NSString *lib = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    if (lib.length && bundleId.length) {
        NSString *prefPath = [[lib stringByAppendingPathComponent:@"Preferences"] stringByAppendingPathComponent:[bundleId stringByAppendingFormat:@".plist"]];
        TrindadeRemoveItemAtPath(prefPath);
    }
}

#pragma mark - Cookies / NSURLCredential

static void TrindadeWipeCookiesAndCredentials(void) {
    NSHTTPCookieStorage *jar = [NSHTTPCookieStorage sharedHTTPCookieStorage];
    for (NSHTTPCookie *c in [jar cookies]) {
        [jar deleteCookie:c];
    }
    [[NSURLCredentialStorage sharedCredentialStorage] removeObserver:(id)jar]; // no-op safety; just ensure iteration done
    // limpar credenciais
    NSDictionary *allCreds = [[NSURLCredentialStorage sharedCredentialStorage] allCredentials];
    for (NSURLProtectionSpace *space in allCreds) {
        NSDictionary *map = allCreds[space];
        for (NSString *user in map) {
            NSURLCredential *cred = map[user];
            [[NSURLCredentialStorage sharedCredentialStorage] removeCredential:cred forProtectionSpace:space];
        }
    }
    NSLog(@"%@ cookies/credentials wiped", kTrindadeTag);
}

#pragma mark - Public reset function

__attribute__((visibility("default")))
void TrindadeResetGuestAccount(void) {
    NSLog(@"%@ === RESET CONTA CONVIDADO INICIADO ===", kTrindadeTag);

    TrindadeWipeGuestDefaults();
    TrindadeWipeGuestFiles();
    TrindadeWipeCookiesAndCredentials();
    TrindadeWipeKeychain();

    // Sinaliza para o app que o próximo login deve ser limpo
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:YES forKey:@"trindadeios_force_fresh_login"];
    [ud setObject:@"TrindadeIOS" forKey:@"trindadeios_last_reset_by"];
    [ud synchronize];

    NSLog(@"%@ === RESET CONTA CONVIDADO CONCLUÍDO ===", kTrindadeTag);
}

static void TrindadeExitAppAfterReset(void) {
    // Fecha limpo para que o app releia o estado sem sessão de convidado.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIApplication *app = [UIApplication sharedApplication];
        // Tentativa gentil: suspender
        [app performSelector:@selector(suspend)];
        // Fallback duro (comum em tweaks internos): exit
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            exit(0);
        });
    });
}

#pragma mark - UI

static UIViewController *TrindadeTopVC(void) {
    UIWindow *key = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) { key = w; break; }
    }
    if (!key) key = [UIApplication sharedApplication].windows.firstObject;
    UIViewController *vc = key.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

static void trindadeShowPanel(void) {
    UIViewController *top = TrindadeTopVC();
    if (!top) return;

    NSString *msg = @"Isso vai limpar os dados de login de convidado (NSUserDefaults, arquivos locais, cookies e keychain do app) e fechar o app para um login novo.\n\nTrindadeIOS";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"TrindadeIOS — Reset Conta Convidado"
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];

    [ac addAction:[UIAlertAction actionWithTitle:@"Resetar conta convidado" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a) {
        TrindadeResetGuestAccount();
        UIAlertController *done = [UIAlertController alertControllerWithTitle:@"TrindadeIOS"
                                                                      message:@"Conta de convidado resetada. O app vai fechar para aplicar."
                                                               preferredStyle:UIAlertControllerStyleAlert];
        [done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *b) {
            TrindadeExitAppAfterReset();
        }]];
        UIViewController *t2 = TrindadeTopVC();
        [t2 presentViewController:done animated:YES completion:nil];
    }]];

    [ac addAction:[UIAlertAction actionWithTitle:@"Cancelar" style:UIAlertActionStyleCancel handler:nil]];
    [top presentViewController:ac animated:YES completion:nil];
}

@interface TrindadeResetButtonWindow : UIWindow
@end
@implementation TrindadeResetButtonWindow
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    // Só captura toque no próprio botão (canto superior)
    if (self.rootViewController && self.rootViewController.view.subviews.count > 0) {
        UIView *btn = self.rootViewController.view.subviews.firstObject;
        CGRect r = [btn convertRect:btn.bounds toView:self];
        return CGRectContainsPoint(CGRectInset(r, -8, -8), point);
    }
    return NO;
}
@end

static UIWindow *gTrindadeWindow = nil;

static void TrindadeInstallButton(void) {
    if (gTrindadeWindow) return;

    UIWindow *win = nil;
    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = nil;
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if (s.activationState == UISceneActivationStateForegroundActive && [s isKindOfClass:[UIWindowScene class]]) {
                scene = (UIWindowScene *)s;
                break;
            }
        }
        if (!scene) return;
        win = [[TrindadeResetButtonWindow alloc] initWithWindowScene:scene];
    } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        win = [[TrindadeResetButtonWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
#pragma clang diagnostic pop
    }

    win.windowLevel = UIWindowLevelAlert + 100;
    win.backgroundColor = [UIColor clearColor];
    win.hidden = NO;
    win.userInteractionEnabled = YES;

    UIViewController *vc = [UIViewController new];
    vc.view.backgroundColor = [UIColor clearColor];
    vc.view.userInteractionEnabled = YES;
    win.rootViewController = vc;

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(12, 60, 44, 44);
    btn.layer.cornerRadius = 22;
    btn.clipsToBounds = YES;
    btn.backgroundColor = [[UIColor colorWithRed:0.10 green:0.10 blue:0.12 alpha:0.92] colorWithAlphaComponent:0.92];
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [UIColor colorWithRed:0.95 green:0.25 blue:0.25 alpha:1.0].CGColor;
    [btn setTitle:@"T" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor colorWithRed:1.0 green:0.35 blue:0.35 alpha:1.0] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:20];

    // Alvo via runtime (sem depender de subclass estática)
    static id target = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class cls = objc_allocateClassPair([NSObject class], "TrindadeResetTarget", 0);
        IMP imp = imp_implementationWithBlock(^(__unused id _self) { trindadeShowPanel(); });
        class_addMethod(cls, @selector(tap), imp, "v@:");
        objc_registerClassPair(cls);
        target = [cls new];
    });
    [btn addTarget:target action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];

    // Pan para mover o botão
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:target action:nil];
    // Pan handler separado
    static id panTarget = nil;
    static dispatch_once_t oncePan;
    dispatch_once(&oncePan, ^{
        Class cls = objc_allocateClassPair([NSObject class], "TrindadeResetPanTarget", 0);
        IMP imp = imp_implementationWithBlock(^(__unused id _self, UIPanGestureRecognizer *g) {
            UIView *v = g.view;
            if (!v || !v.superview) return;
            CGPoint t = [g translationInView:v.superview];
            v.center = CGPointMake(v.center.x + t.x, v.center.y + t.y);
            [g setTranslation:CGPointZero inView:v.superview];
        });
        class_addMethod(cls, @selector(pan:), imp, "v@:@");
        objc_registerClassPair(cls);
        panTarget = [cls new];
    });
    [pan addTarget:panTarget action:@selector(pan:)];
    [btn addGestureRecognizer:pan];

    [vc.view addSubview:btn];
    gTrindadeWindow = win;

    NSLog(@"%@ botão flutuante instalado", kTrindadeTag);
}

#pragma mark - Entry

__attribute__((constructor))
static void TrindadeGuestResetConstructor(void) {
    @autoreleasepool {
        NSLog(@"%@ loaded (TrindadeIOS)", kTrindadeTag);
        // Instala o botão quando o app estiver ativo
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            static dispatch_once_t onceToken;
            dispatch_once(&onceToken, ^{
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    TrindadeInstallButton();
                });
            });
        }];
    }
}
