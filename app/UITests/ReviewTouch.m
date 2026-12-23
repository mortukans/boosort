#import "ReviewTouch.h"
#import <UIKit/UIKit.h>
#import <XCTest/XCTest.h>

// Parts of XCTest that WebDriverAgent also uses. Test code only, never in the app.
@interface NSObject (ReviewTouchPrivate)
- (id)initForTouchAtPoint:(CGPoint)point offset:(double)offset;
- (void)liftUpAtOffset:(double)offset;
- (void)moveToPoint:(CGPoint)point atOffset:(double)offset;
- (id)initWithName:(NSString *)name interfaceOrientation:(NSInteger)orientation;
- (void)addPointerEventPath:(id)path;
- (BOOL)synthesizeWithError:(NSError **)error;
@end

@implementation ReviewTouch

+ (id)record {
    Class type = NSClassFromString(@"XCSynthesizedEventRecord");
    return type ? [[type alloc] initWithName:@"review" interfaceOrientation:1] : nil;
}

+ (BOOL)tapPoints:(NSArray<NSValue *> *)points times:(NSArray<NSNumber *> *)times {
    Class pathType = NSClassFromString(@"XCPointerEventPath");
    id record = [self record];
    if (!pathType || !record || ![record respondsToSelector:@selector(synthesizeWithError:)]) { return NO; }
    for (NSUInteger i = 0; i < points.count; i++) {
        double at = times[i].doubleValue;
        id path = [[pathType alloc] initForTouchAtPoint:points[i].CGPointValue offset:at];
        [path liftUpAtOffset:at + 0.07];
        [record addPointerEventPath:path];
    }
    NSError *error = nil;
    BOOL done = [record synthesizeWithError:&error];
    if (!done) { NSLog(@"[TOUCH] %@", error); }
    return done;
}

+ (BOOL)dragFrom:(CGPoint)from to:(CGPoint)to seconds:(double)seconds {
    Class pathType = NSClassFromString(@"XCPointerEventPath");
    id record = [self record];
    if (!pathType || !record || ![record respondsToSelector:@selector(synthesizeWithError:)]) { return NO; }
    id path = [[pathType alloc] initForTouchAtPoint:from offset:0];
    for (int i = 1; i <= 20; i++) {
        double q = i / 20.0;
        [path moveToPoint:CGPointMake(from.x + (to.x - from.x) * q, from.y + (to.y - from.y) * q) atOffset:0.05 + seconds * q];
    }
    [path liftUpAtOffset:seconds + 0.12];
    [record addPointerEventPath:path];
    NSError *error = nil;
    return [record synthesizeWithError:&error];
}

@end
