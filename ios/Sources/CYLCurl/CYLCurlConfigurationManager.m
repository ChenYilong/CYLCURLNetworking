// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL. See LICENSE-EMASCurl.
//
//  CYLCurlConfigurationManager.m
//  CYLCurl
//
//  Created by CYLCurl on 2025/01/02.
//

#import "CYLCurlConfigurationManager.h"
#import "CYLCurlLogger.h"

@interface CYLCurlConfigurationManager ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, CYLCurlConfiguration *> *configurations;
@property (nonatomic, strong) CYLCurlConfiguration *defaultConfiguration;
@property (nonatomic, strong) dispatch_queue_t queue;
@end

@implementation CYLCurlConfigurationManager

@synthesize defaultConfiguration = _defaultConfiguration;

#pragma mark - Singleton

+ (instancetype)sharedManager {
    static CYLCurlConfigurationManager *manager;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [[CYLCurlConfigurationManager alloc] init];
    });
    return manager;
}

#pragma mark - Initialization

- (instancetype)init {
    self = [super init];
    if (self) {
        _configurations = [NSMutableDictionary new];
        _defaultConfiguration = [CYLCurlConfiguration defaultConfiguration];
        _queue = dispatch_queue_create("com.emas.curl.config.manager", DISPATCH_QUEUE_CONCURRENT);

        CYL_LOG_INFO(@"EC-ConfigManager", @"Configuration manager initialized");
    }
    return self;
}

#pragma mark - Configuration Management

- (void)setConfiguration:(CYLCurlConfiguration *)configuration forID:(NSString *)configID {
    if (!configuration || !configID) {
        CYL_LOG_ERROR(@"EC-ConfigManager", @"Cannot set configuration: nil configuration or ID");
        return;
    }

    dispatch_barrier_async(self.queue, ^{
        self.configurations[configID] = configuration;
        CYL_LOG_DEBUG(@"EC-ConfigManager", @"Stored configuration for ID: %@", configID);
    });
}

- (nullable CYLCurlConfiguration *)configurationForID:(NSString *)configID {
    if (!configID) {
        CYL_LOG_DEBUG(@"EC-ConfigManager", @"Cannot get configuration: nil ID");
        return nil;
    }

    __block CYLCurlConfiguration *config = nil;
    dispatch_sync(self.queue, ^{
        config = self.configurations[configID];
    });

    if (!config) {
        CYL_LOG_DEBUG(@"EC-ConfigManager", @"Configuration not found for ID: %@", configID);
    }

    return config;
}

- (void)removeConfigurationForID:(NSString *)configID {
    if (!configID) {
        CYL_LOG_DEBUG(@"EC-ConfigManager", @"Cannot remove configuration: nil ID");
        return;
    }

    dispatch_barrier_async(self.queue, ^{
        [self.configurations removeObjectForKey:configID];
        CYL_LOG_DEBUG(@"EC-ConfigManager", @"Removed configuration for ID: %@", configID);
    });
}

- (void)removeAllConfigurations {
    dispatch_barrier_async(self.queue, ^{
        [self.configurations removeAllObjects];
        CYL_LOG_INFO(@"EC-ConfigManager", @"Removed all configurations");
    });
}

- (NSArray<NSString *> *)allConfigurationIDs {
    __block NSArray<NSString *> *ids = nil;
    dispatch_sync(self.queue, ^{
        ids = [self.configurations allKeys];
    });
    return ids ?: @[];
}

#pragma mark - Default Configuration

- (CYLCurlConfiguration *)defaultConfiguration {
    __block CYLCurlConfiguration *config = nil;
    dispatch_sync(self.queue, ^{
        config = _defaultConfiguration;
    });
    return config ?: [CYLCurlConfiguration defaultConfiguration];
}

- (void)setDefaultConfiguration:(CYLCurlConfiguration *)configuration {
    if (!configuration) {
        CYL_LOG_ERROR(@"EC-ConfigManager", @"Cannot set nil as default configuration");
        return;
    }

    dispatch_barrier_async(self.queue, ^{
        self->_defaultConfiguration = configuration;
        CYL_LOG_INFO(@"EC-ConfigManager", @"Updated default configuration");
    });
}

#pragma mark - Debug

- (NSString *)description {
    __block NSUInteger count = 0;
    dispatch_sync(self.queue, ^{
        count = self.configurations.count;
    });

    return [NSString stringWithFormat:@"<%@: %p, configurations=%lu>",
            NSStringFromClass([self class]),
            self,
            (unsigned long)count];
}

@end
