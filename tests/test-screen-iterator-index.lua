---------------------------------------------------------------------------
-- Regression test: screen indices stay unique, so `for s in screen do` ends.
--
-- The screen iterator (luaA_screen_call) is stateless and derives the next
-- screen from the previous one's index. A hotplugged monitor used to take its
-- index from counting monitors, which cannot see fake screens, so plugging an
-- output in while a fake screen existed produced two screens with the same
-- index. From there the iterator handed out the same screen forever: Lua spun
-- inside `for s in screen do`, the compositor stopped processing input, and
-- even VT switching was gone.
--
-- Steps:
--   1. Split screen 1 into a real half plus a fake half (awful.screen.split)
--   2. Add an output while that fake screen exists
--   3. Assert every screen has a unique index and matches its position
--   4. Assert the iterator visits each screen exactly once and terminates
---------------------------------------------------------------------------

local runner = require("_runner")

print("TEST: Starting screen-iterator-index test")

if not awesome._test_add_output then
    io.stderr:write("SKIP: awesome._test_add_output not available\n")
    awesome.quit()
    return
end

local initial_screen_count = screen.count()
local fake_screen = nil
local real_half = nil

-- Walk the screen list the way Lua code does, but bounded: a regression makes
-- the iterator loop forever, and a hanging test is a much worse failure mode
-- than a failing one.
local function walk_screens()
    local limit = screen.count() + 10
    local visited, order, repeated = {}, {}, false
    local steps = 0

    for s in screen do
        steps = steps + 1
        if visited[s] then
            repeated = true
            break
        end
        visited[s] = true
        table.insert(order, s)
        if steps >= limit then
            break
        end
    end

    return order, repeated, steps
end

local function assert_indices_unique(context)
    local seen = {}
    for i = 1, screen.count() do
        local s = screen[i]
        assert(s, context .. ": screen[" .. i .. "] is nil")
        assert(not seen[s.index],
            context .. ": index " .. tostring(s.index) .. " used twice")
        assert(s.index == i,
            context .. ": screen at position " .. i ..
            " reports index " .. tostring(s.index))
        seen[s.index] = true
    end
end

local function assert_iterator_ok(context)
    local order, repeated, steps = walk_screens()
    assert(not repeated,
        context .. ": iterator returned the same screen twice after " ..
        steps .. " steps")
    assert(#order == screen.count(),
        context .. ": iterator visited " .. #order .. " screens, expected " ..
        screen.count())
    print("TEST:   " .. context .. ": iterator visited " .. #order .. " screens OK")
end

local steps = {
    -- Step 1: baseline, before anything is split
    function()
        assert_indices_unique("baseline")
        assert_iterator_ok("baseline")
        return true
    end,

    -- Step 2: split screen 1 the way awful.screen.split() does
    function()
        local s = screen[1]
        local geo = s.geometry
        local half = math.floor(geo.width / 2)

        real_half = s
        s:fake_resize(geo.x + half, geo.y, geo.width - half, geo.height)
        fake_screen = screen.fake_add(geo.x, geo.y, half, geo.height)

        assert(fake_screen and fake_screen.valid, "fake_add failed")
        assert(screen.count() == initial_screen_count + 1,
            "screen count should have grown, got " .. screen.count())
        print("TEST:   split screen 1, count = " .. screen.count())

        assert_indices_unique("after split")
        assert_iterator_ok("after split")
        return true
    end,

    -- Step 3: add an output while the fake screen exists
    function()
        local name = awesome._test_add_output(800, 600)
        assert(name, "_test_add_output returned nil")
        print("TEST:   added output " .. tostring(name))
        return true
    end,

    -- Step 4: this is what used to produce a duplicate index
    function()
        if screen.count() < initial_screen_count + 2 then return end
        print("TEST:   count after hotplug = " .. screen.count())
        assert_indices_unique("after hotplug")
        assert_iterator_ok("after hotplug")
        return true
    end,

    -- Step 5: removing the fake half must keep the list consistent
    function()
        fake_screen:fake_remove()
        assert(not fake_screen.valid, "fake screen still valid after remove")
        assert_indices_unique("after fake_remove")
        assert_iterator_ok("after fake_remove")
        return true
    end,
}

runner.run_steps(steps)
