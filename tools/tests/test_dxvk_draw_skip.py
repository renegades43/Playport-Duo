# SPDX-License-Identifier: GPL-3.0-or-later
"""Compile and exercise dxvk 0010's rules for skipping a draw (decision 0186): which render targets
are drawn every frame, and how long one frame may wait for pipelines. The header is the patch's own."""
import pathlib
import shutil
import subprocess
import tempfile
import unittest

from test_dxvk_memory_drain import ROOT, added

PATCH = next((ROOT / "patches/dxvk").glob("0010-*.patch"))
HEADER = "src/dxvk/dxvk_draw_skip.h"

TEST_CPP = r'''
#include "dxvk_draw_skip.h"
#include <cassert>
#include <cstdio>

using namespace dxvk;

static void history() {
    DxvkTargetHistory h;
    assert(!h.steady(0) && !h.steady(1));          /* never drawn to */

    for (uint64_t f = 10; f < 15; f++) {
        h.drawn(f);
        h.drawn(f);                                /* a second pass in the frame counts once */
        assert(!h.steady(f));                      /* the current frame does not count */
    }
    assert(h.steady(15));                          /* frames 10-14, before or after 15's first pass */
    h.drawn(15);
    assert(h.steady(15));

    assert(!h.steady(17));                         /* frame 16 left it out */
    h.drawn(17);
    assert(!h.steady(17) && !h.steady(18));        /* and the count starts again */
}

static void budget() {
    DxvkSkipBudget b;
    assert(b.left(0) == DxvkSkipBudget::FrameNs);
    b.spend(10'000'000);
    assert(b.left(0) == 20'000'000);               /* shared by the frame's pipelines */
    b.spend(-5);                                   /* a clock that went back adds nothing */
    assert(b.left(0) == 20'000'000);
    b.spend(90'000'000);
    assert(b.left(0) == 0);
    assert(b.left(1) == DxvkSkipBudget::FrameNs);  /* the next frame has its own */
}

int main() {
    history();
    budget();
    std::puts("ok");
}
'''


@unittest.skipUnless(shutil.which("c++"), "no C++ compiler")
class DxvkDrawSkip(unittest.TestCase):
    def test_rules(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = pathlib.Path(tmp)
            (tmp / "dxvk_draw_skip.h").write_text(added(PATCH, HEADER))
            (tmp / "test.cpp").write_text(TEST_CPP)
            exe = tmp / "skip-test"
            subprocess.run(["c++", "-std=c++17", "-Wall", "-Wextra", "-Werror", "-UNDEBUG",
                            f"-I{tmp}", str(tmp / "test.cpp"), "-o", str(exe)], check=True)
            out = subprocess.run([str(exe)], check=True, capture_output=True, text=True, timeout=60)
            self.assertEqual(out.stdout.strip(), "ok")


if __name__ == "__main__":
    unittest.main()
