@import XCTest;
@import CYLCronet;

/// The names Objective-C callers (for example CYLWebViewController) use must keep working.
@interface CYLCronetObjCVerifyTests : XCTestCase
@end

@implementation CYLCronetObjCVerifyTests

- (void)testObjectiveCNames {
    CYLCronetOptions *options = [CYLCronetOptions new];
    XCTAssertTrue(options.enableQuic && options.enableHttp2 && options.enableBrotli);
    options.userAgent = @"verify";
    options.hostMappings = @{ @"api.cyl.test": @"127.0.0.1" };
    XCTAssertEqualObjects([CYLCronet hostResolverRulesForMappings:options.hostMappings], @"MAP api.cyl.test 127.0.0.1");
    XCTAssertEqualObjects(CYLCronet.errorDomain, @"CYLCronet");
    // Referencing the selectors keeps this test from starting a second engine in the same process.
    XCTAssertTrue([CYLCronet respondsToSelector:@selector(startWithOptions:)]);
    XCTAssertTrue([CYLCronet respondsToSelector:@selector(setHostMappings:)]);
    XCTAssertTrue([CYLCronet respondsToSelector:@selector(installIntoSessionConfiguration:)]);
    XCTAssertTrue([CYLCronet respondsToSelector:@selector(requestWithURL:method:headers:body:completion:)]);
}

@end
