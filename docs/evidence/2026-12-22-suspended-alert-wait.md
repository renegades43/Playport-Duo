# BALL x PIT: a suspended thread ran on after an alert wait

**Date:** 2026-12-22. **Kind:** one Playport report from the phone (two plays, both crashed), a read of
the suspend path, host tests. **Not run on a phone.**

## What the report shows

Both plays of BALL x PIT (app 2062430, Unity with IL2CPP, default settings) ended with `c0000005`
about 3.5 s after the game's process started, at the same guest address, on two worker threads.

| | play 1 | play 2 |
| --- | --- | --- |
| threads | `014c`, `0150` | `0140`, `0144` |
| guest `rip` | `3000000073f51526` | `f800000073f51526` |
| late hold (`[real-susp]`) at the fault's own pc | `0150`, 24 tries | `0140`, 9 tries; `0144`, 15 tries |
| late holds earlier in the play | 0 | 0 (640 suspend operations, 285 deferred) |

- `rip` is a pointer into `GameAssembly.dll` read one byte off: `f8 000000 73f51526` is bytes 1-7 of
  one pointer and byte 0 of the next. `rdx` is shifted the same way.
- The object's class pointer is odd (`[rcx] = 74c12531b1`, `[rbx] = 74c125e9e1`), so the virtual call
  read its method from the class one byte off.
- The late holds show the server still counted these threads as suspended when they faulted.

IL2CPP's liveness pass (unused-asset unloading) stops the other threads, then marks each object it
visits by setting bit 0 of its class pointer. That is known from Unity's shipped IL2CPP source, not
from the report; it fits every value above.

## Why a suspended thread ran

`SuspendThread`'s Mach hold is deferred while the target is in host code, and retried every 1 ms, then
up to every 32 ms ([PLA-93](2026-10-08-pla93-suspend-in-fex.md), "Residual risk"). Server waits, ppsync
waits and `Sleep` do not end while a thread is suspended. `NtWaitForAlertByThreadId` did: it sleeps on
its own futex word, which ppsync's freeze does not reach. It is behind condition variables, SRW locks,
critical sections and `WaitOnAddress`.

The report does not name the wait the two threads left. This one is inferred: they were deferred for 9
to 24 tries, no FEX deferral was logged before the fault, and it is the only long in-process wait that
a suspended thread could leave.

## The change

- `build/ppsync`: `ppsync_is_frozen`, `ppsync_hold`.
- wine-unix 0210: `NtWaitForAlertByThreadId` holds a suspended thread before it returns.
- madeira-unix 0302: not when FEX made the wait or holds a lock, which would bring back PLA-93's freeze.
- Log: `[real-susp] alert-wait hold #n tid=…`, the first 64.

## Checks

- `ppsync_test` (`test_hold`), plain and under ThreadSanitizer and AddressSanitizer.
- The two new ntdll functions, taken from the patched trees and built on Linux with stubs: a suspended
  thread stays until resumed, runs an APC meanwhile, and a wait made by FEX is not held.
- Not compiled for iOS and not played. Phone gates: BALL x PIT past its first load, and a game that
  suspends threads already (Unity with Mono), for freezes.

## Limits

- A thread stopped in a short host call still runs until the first retry, about 1 ms.
- An i386 program's waits go through FEX's WoW64 module, so they are not held.
