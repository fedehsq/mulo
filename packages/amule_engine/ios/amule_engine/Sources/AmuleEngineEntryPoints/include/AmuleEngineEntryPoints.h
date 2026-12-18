// The engine's entry points, as the two frameworks export them (each exports
// exactly these, checked by tool/engine_ios.sh): the frameworks carry no
// header, so the plugin declares them here. Patch
// tool/ios_patches/0001 defines them.
#ifndef AMULE_ENGINE_ENTRY_POINTS_H
#define AMULE_ENGINE_ENTRY_POINTS_H

// amuled's `main`, run on a thread of the host's: it returns only when the
// daemon ends (on iOS, in practice, never: the process is killed).
int amuled_main(int argc, char **argv);

// Saves every part file, the known files, the credits and the statistics on
// amuled's own thread, waiting up to `timeoutMs`. 0 saved, 1 timed out,
// -1 amuled not running.
int amuled_save_now(int timeoutMs);

// amuleapi's `main`, run on a thread of the host's.
int amuleapi_main(int argc, char **argv);

#endif
