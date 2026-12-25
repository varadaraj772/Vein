// Why this is Objective-C: a color that follows light and dark mode is made from a block, which Blood
// 0.0.22 cannot pass here (see rules.m).
#import "events.h"

static NSColor *mix(uint32_t rgb, double alpha)
{
    return [NSColor colorWithSRGBRed:(rgb >> 16 & 255) / 255.0 green:(rgb >> 8 & 255) / 255.0
                                blue:(rgb & 255) / 255.0 alpha:alpha];
}

// `kind` is a VeinColor.
NSColor *vein_theme(uint32_t kind)
{
    static const struct { uint32_t light, dark; double light_alpha, dark_alpha; } colors[] = {
        [VeinAccent] = { 0xdc1f3a, 0xff4d66, 1, 1 },
        [VeinSurface] = { 0xf7f4f4, 0x1c1819, 1, 1 },
        [VeinField] = { 0xffffff, 0x2b2527, 1, 1 },
        [VeinSelected] = { 0xdc1f3a, 0xff4d66, 0.15, 0.26 },
        [VeinHover] = { 0x000000, 0xffffff, 0.05, 0.07 },
        [VeinPrivateSurface] = { 0x1a070c, 0x1a070c, 1, 1 },
        [VeinIconPlate] = { 0xffffff, 0xffffff, 0, 0.88 },
    };
    static NSColor *made[sizeof colors / sizeof *colors];
    if (!made[kind]) {
        NSColor *light = mix(colors[kind].light, colors[kind].light_alpha);
        NSColor *dark = mix(colors[kind].dark, colors[kind].dark_alpha);
        made[kind] = [NSColor colorWithName:nil dynamicProvider:^(NSAppearance *look) {
            NSAppearanceName name = [look bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
            return [name isEqualToString:NSAppearanceNameDarkAqua] ? dark : light;
        }];
    }
    return made[kind];
}

void *vein_color(uint32_t kind) { return (__bridge void *)vein_theme(kind); }
