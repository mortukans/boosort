#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Real touches on the simulator screen (points), all in one gesture record, so they come at a human pace.
/// XCUICoordinate.tap() asks the accessibility service first, which takes seconds on the CI machine.
@interface ReviewTouch : NSObject
/// points: NSValue of CGPoint. times: seconds from now, when each finger goes down. NO if this Xcode has no such API.
+ (BOOL)tapPoints:(NSArray<NSValue *> *)points times:(NSArray<NSNumber *> *)times;
+ (BOOL)dragFrom:(CGPoint)from to:(CGPoint)to seconds:(double)seconds;
@end

NS_ASSUME_NONNULL_END
