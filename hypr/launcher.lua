-- SUPER+SPACE launcher (lagz0ne.switcher): open windows as live snapshots
-- grouped by app, plus fuzzy search over windows, apps and Omarchy settings.
-- Focuses what is open, launches what is not. The Omarchy menu stays one
-- result away ("Omarchy menu") and on its own key.
hl.unbind("SUPER + SPACE")
o.bind("SUPER + SPACE", "Launcher", "omarchy-shell shell toggle lagz0ne.switcher")

-- The launcher appears instantly, like Omarchy's own menu.
hl.layer_rule({ match = { namespace = "^omarchy-switcher$" }, no_anim = true, animation = "none" })
