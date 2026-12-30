# Waybar centre pill (native SwayNC)

The 36px bar height, typography and date/time format are unchanged. The centre
pill contains the clock and a bell that disappears when SwayNC history is empty.
Left-click either to toggle the native SwayNC centre; right-click to toggle DND.

The existing SwayNC control centre contains the built-in calendar at the top,
followed by the existing inhibitors, title, DND and notification widgets.
The centre is horizontally centred, with a top margin below Waybar.
Popup notifications still appear on the right. There is only one native
control-centre window: no separate calendar, GTK4 layer-shell Python bindings,
custom graphical service or additional notification daemon.

A small Python/Gio listener reads notification count, visibility, DND and
inhibition state via SwayNC's GetSubscribeData / SubscribeV2 D-Bus interface.
A count increase while closed marks history unread. Opening marks it seen.
An unchanged, non-inhibited arrival/update event may also mark it unread
(e.g. a replacement); the count-only signal cannot distinguish all transient
notifications from replacements. Same-count updates during inhibition are not
inferred as arrivals. After Waybar restarts, existing closed history is
conservatively marked unread. Notification contents are not read or stored.

The only explicitly added package dependency is python3-gi, already present on
the target machine. SwayNC itself supplies its native calendar.

Run `/usr/bin/python3 installer/tests/test-centre-panel.py` for state/layout
and isolated D-Bus transport regression; `--state-only` skips the private bus.
Reload config and CSS with `swaync-client -R` and `swaync-client -rs`, then
restart Waybar. On the target, verify notification popups, bell state, clicking
the clock/bell, Escape, Clear All, month navigation, DND and narrower pills.
Actual GTK rendering must be checked on the target compositor.
