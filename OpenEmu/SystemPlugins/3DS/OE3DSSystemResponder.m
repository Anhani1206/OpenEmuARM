/*
 Copyright (c) 2026, OpenEmu Team
*/
#import "OE3DSSystemResponder.h"
#import <OpenEmuBase/OELibretroCoreTranslator.h>

@implementation OE3DSSystemResponder

static const uint8_t k3DSLibretroMap[] = {
    4, 5, 6, 7, 8, 0, 9, 1, 10, 11, 3, 2, 0xFF, 0xFF, 0xFF
};

@dynamic client;

+ (Protocol *)gameSystemResponderClientProtocol
{
    return @protocol(OENDSSystemResponderClient);
}

- (void)pressEmulatorKey:(OESystemKey *)aKey
{
    id client = (id)self.client;
    NSUInteger key = aKey.key;
    if ([client conformsToProtocol:@protocol(OEBridgeInputTranslation)]) {
        uint8_t button = key < sizeof(k3DSLibretroMap) ? k3DSLibretroMap[key] : 0xFF;
        [(id<OEBridgeInputTranslation>)client receiveLibretroButton:button
                                                              forPort:aKey.player - 1
                                                              pressed:YES];
        return;
    }
    [client didPushNDSButton:(OENDSButton)key forPlayer:aKey.player];
}

- (void)releaseEmulatorKey:(OESystemKey *)aKey
{
    id client = (id)self.client;
    NSUInteger key = aKey.key;
    if ([client conformsToProtocol:@protocol(OEBridgeInputTranslation)]) {
        uint8_t button = key < sizeof(k3DSLibretroMap) ? k3DSLibretroMap[key] : 0xFF;
        [(id<OEBridgeInputTranslation>)client receiveLibretroButton:button
                                                              forPort:aKey.player - 1
                                                              pressed:NO];
        return;
    }
    [client didReleaseNDSButton:(OENDSButton)key forPlayer:aKey.player];
}

- (void)mouseDownAtPoint:(OEIntPoint)point
{
    [self.client didTouchScreenPoint:point];
}

- (void)mouseUpAtPoint
{
    [self.client didReleaseTouch];
}

@end
