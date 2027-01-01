// ZORBIQ Games ortak çökme kaydı (Firebase Crashlytics). Ana kopya: lockie/Tools/firebase.
// Pod yoksa boş işlevlere dönüşür. Rıza yoksa (ZorbiqAnalytics.mm → "ZorbiqConsent") hiçbir kayıt gönderilmez.
#import <Foundation/Foundation.h>

#if __has_include(<FirebaseCrashlytics/FirebaseCrashlytics.h>)
#import <FirebaseCore/FirebaseCore.h>
#import <FirebaseCrashlytics/FirebaseCrashlytics.h>

@interface ZorbiqCrashConsent : NSObject @end
@implementation ZorbiqCrashConsent
+ (void)load
{
    [NSNotificationCenter.defaultCenter addObserverForName:@"ZorbiqConsent" object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *n) {
        BOOL ok = [n.object boolValue];
        [FIRCrashlytics.crashlytics setCrashlyticsCollectionEnabled:ok];
        // Ret: önceki açılışlardan bekleyen kayıtlar silinir. Bu açılışın kaydı telefonda kalır, gönderilmez; sonraki açılışta burada silinir.
        if (!ok) [FIRCrashlytics.crashlytics deleteUnsentReports];
    }];
}
@end

extern "C" void ZorbiqCrash_Error(const char *name, const char *stack)
{
    NSString *n = [NSString stringWithUTF8String:name ?: ""], *s = [NSString stringWithUTF8String:stack ?: ""];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (FIRApp.defaultApp == nil) return;
        FIRExceptionModel *m = [FIRExceptionModel exceptionModelWithName:n reason:@"C#"];
        NSMutableArray *f = [NSMutableArray new];
        for (NSString *line in [s componentsSeparatedByString:@"\n"]) if (line.length > 0 && f.count < 20) [f addObject:[FIRStackFrame stackFrameWithSymbol:line file:@"" line:0]];
        m.stackTrace = f;
        [FIRCrashlytics.crashlytics recordExceptionModel:m];
    });
}
#else
extern "C" void ZorbiqCrash_Error(const char *name, const char *stack) {}
#endif
