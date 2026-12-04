#include <CoreMediaIO/CMIOHardware.h>
#include <stdio.h>
#include <stdlib.h>

int main(void) {
  CMIOObjectPropertyAddress list = { kCMIOHardwarePropertyDevices,
    kCMIOObjectPropertyScopeGlobal, kCMIOObjectPropertyElementMain };
  CMIOObjectPropertyAddress running = { kCMIODevicePropertyDeviceIsRunningSomewhere,
    kCMIOObjectPropertyScopeGlobal, kCMIOObjectPropertyElementMain };
  UInt32 size = 0, used = 0;
  if (CMIOObjectGetPropertyDataSize(kCMIOObjectSystemObject, &list, 0, NULL, &size) != noErr)
    return 2;
  CMIOObjectID *devices = malloc(size ? size : 1);
  if (!devices) return 2;
  if (CMIOObjectGetPropertyData(kCMIOObjectSystemObject, &list, 0, NULL, size, &used, devices) != noErr) {
    free(devices);
    return 2;
  }
  for (UInt32 i = 0; i < used / sizeof(*devices); i++) {
    UInt32 active = 0, activeSize = 0;
    if (CMIOObjectGetPropertyData(devices[i], &running, 0, NULL, sizeof(active), &activeSize, &active) == noErr && active) {
      free(devices);
      puts("on");
      return 0;
    }
  }
  free(devices);
  puts("off");
  return 0;
}
