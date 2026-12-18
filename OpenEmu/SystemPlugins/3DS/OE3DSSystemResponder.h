/*
 Copyright (c) 2026, OpenEmu Team
*/
@import OpenEmuSystem;
#import "OENDSSystemResponderClient.h"

OE_EXPORTED_CLASS
@interface OE3DSSystemResponder : OESystemResponder
@property(nonatomic, weak) id<OENDSSystemResponderClient> client;
@end
