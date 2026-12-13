#import "LCCaptureDevice.h"
#import <UIKit/UIKit.h>

@implementation LCCaptureDevice

+ (BOOL)requiresCameraAuthorization {
    // The presence of the AVFoundation selectors on iOS 7 is insufficient.
    // The production legacy targets use the capture session directly.
    return [[[UIDevice currentDevice] systemVersion] integerValue] >= 8;
}

+ (AVCaptureDevice *)backVideoDevice {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    NSArray *devices = [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo];
#pragma clang diagnostic pop
    AVCaptureDevice *fallback = nil;

    for (AVCaptureDevice *device in devices) {
        if (!fallback) {
            fallback = device;
        }

        if (device.position == AVCaptureDevicePositionBack) {
            return device;
        }
    }

    return fallback ?: [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
}

@end
