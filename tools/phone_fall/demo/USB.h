#import <Foundation/Foundation.h>

@interface USB : NSObject
@property (copy) void (^receive)(NSArray *packets);
- (void)start;
- (void)stop;
- (void)command:(NSString *)command;
- (void)finish;
@end
