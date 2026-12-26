#import <Foundation/Foundation.h>

@protocol ControlServerDelegate <NSObject>
- (NSDictionary *)controlHandleCommand:(NSDictionary *)request;
@end

@interface ControlServer : NSObject

@property (nonatomic, weak) id<ControlServerDelegate> delegate;
@property (nonatomic, assign, readonly) BOOL running;

- (BOOL)startAtPath:(NSString *)socketPath;
- (void)stop;

@end
