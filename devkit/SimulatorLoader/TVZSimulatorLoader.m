#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <os/log.h>

#ifndef TVZ_SIMULATOR_RELEASE
#error TVZ_SIMULATOR_RELEASE must name the workspace simulator release link.
#endif

// Inserted into every process of one simulator by devkit/sim-restart.sh; loads this project only.
static void TVZLoadSimulatorLibrary(NSString *path) {
    if (!dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL))
        os_log_error(OS_LOG_DEFAULT, "Touch-Viz simulator loader failed: %{public}@ %{public}s", path, dlerror());
}

__attribute__((constructor)) static void TVZLoadSimulatorBuild(void) {
    @autoreleasepool {
        NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
        if ([bundle isEqualToString:@"com.apple.springboard"])
            TVZLoadSimulatorLibrary([TVZ_SIMULATOR_RELEASE stringByAppendingPathComponent:@"TouchViz.dylib"]);
        if ([bundle isEqualToString:@"com.apple.Preferences"])
            TVZLoadSimulatorLibrary(@"/opt/simject/PreferenceLoader.dylib");
    }
}
