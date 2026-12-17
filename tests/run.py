"""Runs every test suite against ../GoldSplit.lua in a mock WoW client.

Needs Python with the lupa package (pip install lupa). Run it from this folder:
    python run.py
"""
import glob
import sys

import lupa.lua51 as lupa

failed = False
for suite in sorted(glob.glob("t1*.lua")):
    if suite == "t100_common.lua":
        continue
    lua = lupa.LuaRuntime()
    try:
        lua.execute('dofile("%s")' % suite)
        if lua.eval("FAIL") != 0:
            failed = True
    except Exception as err:  # a Lua error inside a suite
        failed = True
        print("ERROR in %s: %s" % (suite, str(err)[:500]))
sys.exit(1 if failed else 0)
