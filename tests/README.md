# Tests

`mock.lua` is a small stand-in for the WoW client. The `t1*.lua` suites load `GoldSplit.lua`
into it and check behaviour: run tracking, splits, the reset-alt loop, the setup window,
instance counting, a fresh install against an existing save, and more.

Run them with `python run.py` (needs the `lupa` package). Each suite prints how many checks
passed and failed.

The mock is not the game. It catches logic errors and Lua errors, not how things look.
