#import <Foundation/Foundation.h>
#import "LEDLevels.h"

@interface SSTorch : NSObject
@property(nonatomic, readonly) BOOL connected;
- (BOOL)applyMode:(SSMode)mode percent:(int)percent error:(NSString **)message;
- (NSString *)lastDiagnostic;
- (BOOL)restoreMode;
- (BOOL)stop:(NSString **)message;
@end
