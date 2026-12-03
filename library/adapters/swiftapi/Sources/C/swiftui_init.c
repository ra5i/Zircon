// Install the Observation -> SwiftUI bridge when ZirconSwiftAPICompat loads.
extern void zr_swiftui_install_observation(void);
__attribute__((constructor)) static void zr_swiftui_init(void) { zr_swiftui_install_observation(); }
