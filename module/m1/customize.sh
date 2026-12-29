#!/system/bin/sh
# Refuse installation on any build other than the verified gta4l ROM.
EXPECTED_FINGERPRINT='samsung/gta4leea/gta4l:12/SP1A.210812.016/T505XXS8CXG1:user/release-keys'
EXPECTED_DISPLAY_ID='CP2A.260605.016'

fp=$(getprop ro.build.fingerprint)
did=$(getprop ro.build.display.id)
if [ "$fp" != "$EXPECTED_FINGERPRINT" ] || [ "$did" != "$EXPECTED_DISPLAY_ID" ]; then
    ui_print "Unsupported build:"
    ui_print "  fingerprint  = $fp"
    ui_print "  display.id   = $did"
    ui_print "  expected     = $EXPECTED_FINGERPRINT / $EXPECTED_DISPLAY_ID"
    abort "This module is built only for the verified gta4l ROM build."
fi
ui_print "Build verified: $did"
