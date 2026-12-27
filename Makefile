PACKAGE  = mobileterminal
VERSION  = 2.5-1
ARCH     = iphoneos-arm
APP_NAME = Terminal.app
EXEC     = Terminal

NAME     = Polina
SURNAME  = Sireneva
EMAIL    = aalx2176@gmail.com

CC       ?= armv7-apple-ios6-clang
STRIP    ?= llvm-strip
LDID     ?= ldid
DPKG_DEB ?= dpkg-deb

BUILD_DIR = build
APP_DIR   = $(BUILD_DIR)/$(APP_NAME)
PKG_DIR   = $(BUILD_DIR)/.pkg
DEB_FILE  = $(BUILD_DIR)/$(PACKAGE)_$(VERSION)_$(ARCH).deb
TOOL_BIN  = $(BUILD_DIR)/mterm

C_SRCS = \
	Sources/Terminal/vt_term.c

OBJC_SRCS = \
	Sources/main.m \
	Sources/AppDelegate.m \
	Sources/Misc/Settings.m \
	Sources/Misc/Themes.m \
	Sources/Control/ControlServer.m \
	Sources/Terminal/TerminalSession.m \
	Sources/UI/SkeuoChrome.m \
	Sources/UI/ExtraKeysBar.m \
	Sources/UI/TerminalView.m \
	Sources/UI/SettingsViewController.m \
	Sources/UI/RootViewController.m

C_OBJS    = $(patsubst %.c,$(BUILD_DIR)/obj/%.o,$(C_SRCS))
OBJC_OBJS = $(patsubst %.m,$(BUILD_DIR)/obj/%.o,$(OBJC_SRCS))
OBJS      = $(C_OBJS) $(OBJC_OBJS)

ICONS = \
	Icon.png Icon@2x.png Icon-72.png Icon-72@2x.png \
	Icon-Small.png Icon-Small@2x.png Icon-Small-50.png Icon-Small-50@2x.png icon.png

LAUNCH_IMAGES = \
	Default.png Default@2x.png Default-568h@2x.png \
	Default-Portrait~ipad.png Default-Portrait@2x~ipad.png \
	Default-Landscape~ipad.png Default-Landscape@2x~ipad.png

INCS      = -ISources -ISources/Misc -ISources/Control -ISources/Terminal -ISources/UI
OPTFLAGS ?= -flto=full -O3 -fvisibility=hidden
CFLAGS   ?= $(OPTFLAGS) -Wall -Wextra -Wno-unused-parameter -std=gnu99 $(INCS)
OBJCFLAGS ?= $(OPTFLAGS) -Wall -Wno-unused-parameter -Wno-deprecated-declarations -fobjc-arc $(INCS)
LDFLAGS  ?= -flto=full -Wl,-S,-dead_strip -lobjc -lutil \
	-framework Foundation \
	-framework UIKit \
	-framework CoreGraphics \
	-framework CoreText \
	-framework QuartzCore \
	-framework AudioToolbox \
	-framework AVFoundation

ifeq ($(VERBOSE),1)
V =
v = @\#
else
V = @
v = @
endif

.PHONY: all app tool deb clean

all: app tool

app: $(APP_DIR)/$(EXEC)

tool: $(TOOL_BIN)

$(TOOL_BIN): tools/mterm.c
	$Vmkdir -p $(BUILD_DIR)
	$vprintf '\tCCLD\t%s\n' '$@'
	$V$(CC) $(OPTFLAGS) -Wl,-S,-dead_strip -Wall -Wextra -std=gnu99 $< -o $@
	$vprintf '\tSTRIP\t%s\n' '$@'
	$V$(STRIP) -x $@
	$vprintf '\tLDID\t%s\n' '$@'
	$V$(LDID) -S $@

$(BUILD_DIR)/obj/%.o: %.c
	$Vmkdir -p $(dir $@)
	$vprintf '\tCC\t%s\n' '$<'
	$V$(CC) $(CFLAGS) -c $< -o $@

$(BUILD_DIR)/obj/%.o: %.m
	$Vmkdir -p $(dir $@)
	$vprintf '\tOBJC\t%s\n' '$<'
	$V$(CC) $(OBJCFLAGS) -c $< -o $@

$(APP_DIR)/$(EXEC): $(OBJS) Info.plist
	$Vmkdir -p $(APP_DIR)
	$vprintf '\tLD\t%s\n' '$@'
	$V$(CC) $(OBJS) $(LDFLAGS) -o $@
	$Vcp Info.plist $(APP_DIR)/Info.plist
	$Vfor f in $(ICONS) $(LAUNCH_IMAGES); do \
		[ -f "Resources/$$f" ] && cp "Resources/$$f" $(APP_DIR)/ || true; \
	done
	$Vfor l in Resources/*.lproj; do \
		[ -d "$$l" ] && cp -a "$$l" $(APP_DIR)/ || true; \
	done
	$vprintf '\tSTRIP\t%s\n' '$@'
	$V$(STRIP) -x $@
	$vprintf '\tLDID\t%s\n' '$@'
	$V$(LDID) -S $@

deb: app tool
	$vprintf '\tSTAGE\t%s\n' '$(PKG_DIR)'
	$Vrm -rf $(PKG_DIR)
	$Vmkdir -p -m 755 $(PKG_DIR)/Applications $(PKG_DIR)/usr/bin $(PKG_DIR)/DEBIAN
	$Vfor f in $(ICONS); do \
		[ -f "Resources/$$f" ] && cp "Resources/$$f" $(APP_DIR)/ || true; \
	done
	$Vcp Info.plist $(APP_DIR)/Info.plist
	$Vcp -a $(APP_DIR) $(PKG_DIR)/Applications/
	$Vcp -a $(TOOL_BIN) $(PKG_DIR)/usr/bin/mterm
	$Vchmod 0755 $(PKG_DIR)/usr/bin/mterm
	$VSIZE=$$(du -sk $(PKG_DIR)/Applications $(PKG_DIR)/usr | awk '{s+=$$1} END {print s+0}'); \
	printf '%s\n' \
		"Package: $(PACKAGE)" \
		"Name: MobileTerminal" \
		"Version: $(VERSION)" \
		"Architecture: $(ARCH)" \
		"Section: Terminal_Support" \
		"Priority: optional" \
		"Provides: com.googlecode.mobileterminal" \
		"Replaces: com.googlecode.mobileterminal" \
		"Conflicts: com.googlecode.mobileterminal" \
		"Maintainer: $(NAME) $(SURNAME) <$(EMAIL)>" \
		"Installed-Size: $$SIZE" \
		"Description: terminal emulator for iOS" \
		" Terminal emulator with xterm-256color support, tabs, scrollback," \
		" configurable profiles, and the mterm control utility." \
		>$(PKG_DIR)/DEBIAN/control
	$Vprintf '%s\n' \
		'#!/bin/sh' \
		'mkdir -p /var/mobileterm/themes /var/mobileterm/fonts' \
		'chown -R mobile:mobile /var/mobileterm >/dev/null 2>&1 || true' \
		'chmod 0755 /var/mobileterm /var/mobileterm/themes /var/mobileterm/fonts >/dev/null 2>&1 || true' \
		'su mobile -c uicache >/dev/null 2>&1 || uicache >/dev/null 2>&1 || true' \
		'exit 0' \
		>$(PKG_DIR)/DEBIAN/postinst
	$Vprintf '%s\n' \
		'#!/bin/sh' \
		'su mobile -c uicache >/dev/null 2>&1 || uicache >/dev/null 2>&1 || true' \
		'exit 0' \
		>$(PKG_DIR)/DEBIAN/postrm
	$Vchmod 0644 $(PKG_DIR)/DEBIAN/control
	$Vchmod 0755 $(PKG_DIR)/DEBIAN/postinst $(PKG_DIR)/DEBIAN/postrm
	$vprintf '\tDPKG\t%s\n' '$(DEB_FILE)'
	$Vif [ "$$(id -u)" -eq 0 ]; then \
		chown -R 0:0 $(PKG_DIR); \
		$(DPKG_DEB) --deb-format=2.0 --uniform-compression -Zgzip -b $(PKG_DIR) $(DEB_FILE) >/dev/null; \
	elif $(DPKG_DEB) --help 2>&1 | grep -q -- --root-owner-group; then \
		$(DPKG_DEB) --root-owner-group --deb-format=2.0 --uniform-compression -Zgzip -b $(PKG_DIR) $(DEB_FILE) >/dev/null; \
	elif command -v fakeroot >/dev/null 2>&1; then \
		fakeroot sh -c 'chown -R 0:0 "$$1" && "$$2" --deb-format=2.0 --uniform-compression -Zgzip -b "$$1" "$$3" >/dev/null' _ $(PKG_DIR) $(DPKG_DEB) $(DEB_FILE); \
	else \
		printf 'error: run as root or install fakeroot\n' >&2; \
		rm -rf $(PKG_DIR); \
		exit 1; \
	fi
	$Vrm -rf $(PKG_DIR)

clean:
	$vprintf '\tCLEAN\n'
	$Vrm -rf $(BUILD_DIR)
