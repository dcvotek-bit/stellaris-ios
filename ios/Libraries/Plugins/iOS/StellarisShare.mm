// Paylaşım menüsü (ShareCard.cs): metin + isteğe bağlı görsel → UIActivityViewController
#import <UIKit/UIKit.h>

extern UIViewController* UnityGetGLViewController();

extern "C" void _StellarisShare(const char* text, const char* imagePath)
{
    NSString* t = text ? [NSString stringWithUTF8String:text] : @"";
    NSString* p = imagePath ? [NSString stringWithUTF8String:imagePath] : @"";
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMutableArray* items = [NSMutableArray array];
        if (p.length > 0)
        {
            UIImage* img = [UIImage imageWithContentsOfFile:p];
            if (img != nil) [items addObject:img];
        }
        if (t.length > 0) [items addObject:t];
        if (items.count == 0) return;
        UIActivityViewController* vc = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
        UIViewController* root = UnityGetGLViewController();
        if (root == nil) return;
        // iPad: açılır pencere bir kaynağa bağlanmazsa uygulama çöker
        if (vc.popoverPresentationController != nil)
        {
            vc.popoverPresentationController.sourceView = root.view;
            CGRect b = root.view.bounds;
            vc.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(b), CGRectGetMidY(b), 1, 1);
            vc.popoverPresentationController.permittedArrowDirections = 0;
        }
        [root presentViewController:vc animated:YES completion:nil];
    });
}
