// Loaded into Vein by the location test only: tells WebKit, and only WebKit, that a window which never
// appears is visible. WebKit does not ask about the location for a page that nobody can see.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>
static BOOL (*own_visible)(id, SEL);
static NSUInteger (*own_occlusion)(id, SEL);

static BOOL from_webkit(void *caller)
{
    Dl_info image;
    return dladdr(caller, &image) && image.dli_fname && strstr(image.dli_fname, "WebKit.framework");
}

static BOOL visible(id window, SEL name)
{
    return from_webkit(__builtin_return_address(0)) || own_visible(window, name);
}

static NSUInteger occlusion(id window, SEL name)
{
    return from_webkit(__builtin_return_address(0)) ? NSWindowOcclusionStateVisible : own_occlusion(window, name);
}

__attribute__((constructor)) static void install(void)
{
    own_visible = (void *)method_setImplementation(class_getInstanceMethod(NSWindow.class, @selector(isVisible)), (IMP)visible);
    own_occlusion = (void *)method_setImplementation(class_getInstanceMethod(NSWindow.class, @selector(occlusionState)), (IMP)occlusion);
}
