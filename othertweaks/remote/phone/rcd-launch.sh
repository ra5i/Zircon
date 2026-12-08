#!/bin/sh
# launchd starts this instead of zircon-rcd: a direct launchd spawn of zircon-rcd is killed (-9)
# on Dopamine roothide, while a child of a shell runs. Not exec, so the binary stays a child.
"$(jbroot /usr/bin/zircon-rcd)"
