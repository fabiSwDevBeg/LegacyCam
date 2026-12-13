#import <AVFoundation/AVFoundation.h>

@interface LCCaptureDevice : NSObject

+ (BOOL)requiresCameraAuthorization;
+ (AVCaptureDevice *)backVideoDevice;

@end
