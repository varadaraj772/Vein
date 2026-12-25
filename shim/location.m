// Why this is Objective-C: on a Mac WebKit leaves finding the location to the browser, and CoreLocation
// reports it to a delegate. Pages get it only after the user agreed; see access.m.
//
// WebKit takes positions through its C functions. They are exported but have no public header; these
// declarations are from WKGeolocationManager.h, WKGeolocationPosition.h and WKContext.h.
#import "events.h"
#import <CoreLocation/CoreLocation.h>

typedef const void *Manager;
typedef struct {
    int version;
    const void *info;
    void (*start)(Manager, const void *);
    void (*stop)(Manager, const void *);
} Provider;

extern Manager WKContextGetGeolocationManager(const void *pool) __attribute__((weak_import));
extern void WKGeolocationManagerSetProvider(Manager, const Provider *) __attribute__((weak_import));
extern const void *WKGeolocationPositionCreate(double time, double latitude, double longitude, double accuracy)
    __attribute__((weak_import));
extern void WKGeolocationManagerProviderDidChangePosition(Manager, const void *position) __attribute__((weak_import));
extern void WKGeolocationManagerProviderDidFailToDeterminePosition(Manager) __attribute__((weak_import));
extern void WKRelease(const void *) __attribute__((weak_import));

@interface VeinLocation : NSObject <CLLocationManagerDelegate>
@property Manager manager;
@property (strong) CLLocationManager *finder;
@end

static VeinLocation *location;
// Where hidden test runs are. They never ask macOS, which would show its own question.
static CLLocation *test_place;

void vein_test_place(double latitude, double longitude)
{
    test_place = [[CLLocation alloc] initWithLatitude:latitude longitude:longitude];
}

@implementation VeinLocation

- (void)report:(CLLocation *)place
{
    if (!place) {
        return WKGeolocationManagerProviderDidFailToDeterminePosition(self.manager);
    }
    const void *position = WKGeolocationPositionCreate(place.timestamp.timeIntervalSince1970, place.coordinate.latitude,
                                                       place.coordinate.longitude, MAX(place.horizontalAccuracy, 0));
    WKGeolocationManagerProviderDidChangePosition(self.manager, position);
    WKRelease(position);
}

- (void)start
{
    if (NSApp.activationPolicy != NSApplicationActivationPolicyRegular) {
        return dispatch_async(dispatch_get_main_queue(), ^{ [self report:test_place]; });
    }
    if (!self.finder) {
        self.finder = [CLLocationManager new];
        self.finder.delegate = self;
        self.finder.desiredAccuracy = kCLLocationAccuracyHundredMeters;
    }
    // macOS asks the user once whether Vein may know the location at all.
    [self.finder requestWhenInUseAuthorization];
    [self.finder startUpdatingLocation];
}

- (void)locationManager:(CLLocationManager *)finder didUpdateLocations:(NSArray<CLLocation *> *)places
{
    [self report:places.lastObject];
}

- (void)locationManager:(CLLocationManager *)finder didFailWithError:(NSError *)error
{
    // Unknown means not yet.
    if (error.code != kCLErrorLocationUnknown) {
        [self report:nil];
    }
}

@end

static void start(Manager manager, const void *info) { [location start]; }
static void stop(Manager manager, const void *info) { [location.finder stopUpdatingLocation]; }

// Lets pages made from `config` have the location, once they are allowed to.
void vein_offer_location(void *config)
{
    if (location || !WKContextGetGeolocationManager || !WKGeolocationManagerSetProvider || !WKGeolocationPositionCreate
        || !WKGeolocationManagerProviderDidChangePosition || !WKGeolocationManagerProviderDidFailToDeterminePosition || !WKRelease) {
        return;
    }
    location = [VeinLocation new];
    location.manager = WKContextGetGeolocationManager((__bridge void *)((__bridge WKWebViewConfiguration *)config).processPool);
    static const Provider provider = { 0, NULL, start, stop };
    WKGeolocationManagerSetProvider(location.manager, &provider);
}
