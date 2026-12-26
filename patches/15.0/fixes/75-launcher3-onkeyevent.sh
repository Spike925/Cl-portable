#!/usr/bin/env bash
# scope: all
# frameworks/base added ISystemUiProxy.onKeyEvent(int); Launcher3 does not implement it.
set -euo pipefail
# Evolution X only: skip on other ROMs.
grep -qs '^EVO_VERSION' vendor/lineage/config/version.mk || exit 0
f=packages/apps/Launcher3/quickstep/src/com/android/quickstep/SystemUiProxy.java
[[ -f "$f" ]] || exit 0
grep -q 'void onKeyEvent(int' "$f" && exit 0
python3 - "$f" <<'PY'
import sys
path = sys.argv[1]
src = open(path, encoding="utf-8").read()
anchor = "    @Override\n    public void onImeSwitcherPressed() {"
method = """    @Override
    public void onKeyEvent(int keycode) {
        if (mSystemUiProxy != null) {
            try {
                mSystemUiProxy.onKeyEvent(keycode);
            } catch (RemoteException e) {
                Log.w(TAG, "Failed call onKeyEvent", e);
            }
        }
    }

"""
if src.count(anchor) != 1:
    sys.exit("75-launcher3-onkeyevent: insertion point not found")
open(path, "w", encoding="utf-8").write(src.replace(anchor, method + anchor))
PY
