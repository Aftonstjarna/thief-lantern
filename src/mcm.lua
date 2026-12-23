if mcm_registry and mcm_registry.register then
    mcm_registry.register({
        id = "ae_lantern",
        title = "Lantern",
        subtitle = "Portable streetlamp-head lantern controls, lighting, and gameplay",
        items = {
            { type = "header", label = "Controls" },
            {
                type = "bind",
                filter = "kbm",
                label = "Toggle Lantern (KBM)",
                command = "set ae_lantern_toggle 1",
                desc = "Keyboard/mouse hotkey to toggle the lantern light on or off without pulling out the lantern or arm."
            },
            {
                type = "bind",
                filter = "gamepad",
                label = "Toggle Lantern (Gamepad)",
                command = "set ae_lantern_toggle 1",
                desc = "Optional controller button to toggle the lantern light on or off without pulling out the lantern or arm."
            },
            {
                type = "enum",
                var = "ae_lantern_mode",
                label = "Activation Mode",
                default = 0,
                options = {
                    { 0, "Auto on Select" },
                    { 1, "Use Item to Toggle" }
                },
                desc = "Auto on Select lights the lantern whenever it is selected. Use Item to Toggle lets Use Item turn the lantern on or off and keeps it lit while switching to other items."
            },

            { type = "header", label = "Appearance" },
            {
                type = "bool",
                var = "ae_lantern_enabled",
                label = "Enable Lantern",
                default = 1,
                desc = "Enable or disable the portable lantern item."
            },
            {
                type = "bool",
                var = "ae_lantern_viewmodel",
                label = "Show Held Lantern",
                default = 1,
                desc = "Render the 3D lantern model in front of the camera while lit."
            },
            {
                type = "bool",
                var = "ae_lantern_arm",
                label = "Show Hand & Arm",
                default = 1,
                desc = "Show Garrett's closed-fist arm holding the lantern strap when no weapon is drawn (requires the optional ae_lantern_fist companion mod)."
            },
            {
                type = "enum",
                var = "ae_lantern_model",
                label = "Lantern Model",
                default = 0,
                options = {
                    { 0, "Streetlamp Head" },
                    { 1, "Classic Lantern" },
                    { 2, "Iron Lantern" },
                    { 3, "Hanging Lamp" }
                },
                desc = "Choose the handheld 3D lantern model."
            },
            {
                type = "enum",
                var = "ae_lantern_color",
                label = "Light Color Preset",
                default = 0,
                options = {
                    { 0, "Warm Gold" },
                    { 1, "Neutral White" },
                    { 2, "Cool Moonlight" },
                    { 3, "Gaslight Green" },
                    { 4, "Custom" }
                },
                desc = "Choose a light tint preset or select Custom to use the hue and saturation sliders."
            },
            {
                type = "enum",
                var = "ae_lantern_hue",
                label = "Custom Hue (%)",
                default = 8,
                options = {
                    { 0, "0% (Red)" },
                    { 8, "8% (Amber)" },
                    { 14, "14% (Gold)" },
                    { 25, "25% (Yellow-Green)" },
                    { 33, "33% (Green)" },
                    { 50, "50% (Cyan)" },
                    { 58, "58% (Blue)" },
                    { 72, "72% (Violet)" },
                    { 88, "88% (Magenta)" }
                },
                desc = "Hue used when Light Color Preset is set to Custom."
            },
            {
                type = "enum",
                var = "ae_lantern_sat",
                label = "Custom Saturation (%)",
                default = 78,
                options = {
                    { 0, "0% (White)" },
                    { 20, "20% (Soft)" },
                    { 40, "40% (Muted)" },
                    { 60, "60% (Balanced)" },
                    { 78, "78% (Warm)" },
                    { 100, "100% (Vivid)" }
                },
                desc = "Color saturation used when Light Color Preset is set to Custom."
            },

            { type = "header", label = "Lighting" },
            {
                type = "enum",
                var = "ae_lantern_brightness",
                label = "Brightness",
                default = 100,
                options = {
                    { 50, "50%" },
                    { 75, "75%" },
                    { 100, "100%" },
                    { 125, "125%" },
                    { 150, "150%" },
                    { 175, "175%" },
                    { 200, "200%" }
                },
                desc = "Overall dynamic light intensity."
            },
            {
                type = "enum",
                var = "ae_lantern_range",
                label = "Light Range",
                default = 100,
                options = {
                    { 50, "50%" },
                    { 75, "75%" },
                    { 100, "100%" },
                    { 125, "125%" },
                    { 150, "150%" },
                    { 175, "175%" },
                    { 200, "200%" }
                },
                desc = "Dynamic light falloff radius."
            },
            {
                type = "bool",
                var = "ae_lantern_flicker",
                label = "Flame Flicker",
                default = 1,
                desc = "Gently pulse the lantern light intensity like an open oil flame."
            },

            { type = "header", label = "Gameplay" },
            {
                type = "bool",
                var = "ae_lantern_visibility",
                label = "Stealth Visibility Penalty",
                default = 1,
                desc = "Holding the lit lantern illuminates your light gem and makes guards spot you easily."
            },
            {
                type = "bool",
                var = "ae_lantern_douse",
                label = "Underwater Auto-Douse",
                default = 1,
                desc = "Extinguish and stow the lantern when going underwater."
            },
            {
                type = "bool",
                var = "ae_lantern_droppable",
                label = "Allow Dropping Lantern",
                default = 1,
                desc = "Allow dropping the lantern into the world with Drop Item. If lit when dropped, it stays lit on the ground until picked up or doused. Turning this off recalls a dropped lantern."
            },
            {
                type = "bool",
                var = "ae_lantern_relight",
                label = "Relight Unlit Flames",
                default = 1,
                desc = "Press Use Item (or Attack while holding the lantern) when aimed at an unlit torch, hearth, or candle to relight it."
            },

            { type = "header", label = "Diagnostics" },
            {
                type = "bool",
                var = "ae_lantern_debug",
                label = "Show Diagnostics",
                default = 0,
                desc = "Show live lantern status and error text in the top-left corner."
            }
        }
    })
end
