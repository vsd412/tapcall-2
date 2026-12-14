#import <Cocoa/Cocoa.h>

static NSColor *rgb(int value) {
    return [NSColor colorWithSRGBRed:(value >> 16) / 255.0 green:((value >> 8) & 255) / 255.0
                               blue:(value & 255) / 255.0 alpha:1];
}

static void drawIcon(void) {
    NSBezierPath *tile = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(8,8,112,112)
                                                       xRadius:25 yRadius:25];
    [[[NSGradient alloc] initWithStartingColor:rgb(0x0a141f) endingColor:rgb(0x205064)]
        drawInBezierPath:tile angle:65];
    [rgb(0xd8fff7) setStroke];
    NSBezierPath *phone = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(40,23,48,82)
                                                        xRadius:9 yRadius:9];
    phone.lineWidth = 5;
    [phone stroke];
    NSBezierPath *line = [NSBezierPath bezierPath];
    line.lineJoinStyle = NSLineJoinStyleRound;
    line.lineCapStyle = NSLineCapStyleRound;
    [line moveToPoint:NSMakePoint(23,63)];
    NSPoint points[] = {{48,63}, {57,85}, {69,45}, {78,63}, {105,63}};
    for (int i=0; i<5; i++) [line lineToPoint:points[i]];
    [rgb(0x102732) setStroke];
    line.lineWidth = 15;
    [line stroke];
    [rgb(0x51f2c6) setStroke];
    line.lineWidth = 6;
    [line stroke];
}

int main(int argc, const char **argv) {
    if (argc != 2) return 1;
    @autoreleasepool {
        for (NSNumber *size in @[@16,@32,@128,@256,@512]) {
            for (int scale=1; scale<=2; scale++) {
                int n = size.intValue * scale;
                NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                    pixelsWide:n pixelsHigh:n bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                    isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
                [NSGraphicsContext saveGraphicsState];
                NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
                NSAffineTransform *transform = [NSAffineTransform transform];
                [transform scaleBy:n / 128.0];
                [transform concat];
                drawIcon();
                [NSGraphicsContext restoreGraphicsState];
                NSString *file = [NSString stringWithFormat:@"%s/icon_%@x%@%@.png",argv[1],size,size,
                                  scale == 2 ? @"@2x" : @""];
                if (![[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
                      writeToFile:file atomically:YES]) return 1;
            }
        }
    }
    return 0;
}
