#include <CoreAudio/CoreAudio.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(void) {
  AudioObjectPropertyAddress list = { kAudioHardwarePropertyProcessObjectList,
    kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
  AudioObjectPropertyAddress input = { kAudioProcessPropertyIsRunningInput,
    kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
  UInt32 size = 0;
  if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &list, 0, NULL, &size) != noErr)
    return 2;
  AudioObjectID *processes = malloc(size ? size : 1);
  if (!processes) return 2;
  if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &list, 0, NULL, &size, processes) != noErr) {
    free(processes);
    return 2;
  }
  for (UInt32 i = 0; i < size / sizeof(*processes); i++) {
    UInt32 active = 0, activeSize = sizeof(active);
    if (AudioObjectGetPropertyData(processes[i], &input, 0, NULL, &activeSize, &active) == noErr && active) {
      free(processes);
      puts("on");
      return 0;
    }
  }
  free(processes);
  puts("off");
  return 0;
}
