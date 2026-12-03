########################################################################
# OpenTom dist builder Makefile
#
#	version: 0.3 (X11/JWM experiment)
#
#	http://opentom.free.fr
#
#	Modernised for Docker + GitHub Actions (see README.md).
#	Graphics stack: the Microwindows/nano-X + nxlib stack has been
#	replaced with a real X11 stack: KDrive Xfbdev (xorg-server
#	1.3.0.0, tslib touchscreen input, runs on /dev/fb without
#	kernel VT support) plus JWM as the window manager.  FLTK and
#	SDL are now built against the real libX11/libXext instead of
#	the nxlib shim.
#
#	X11 package versions are deliberately from the 2006-2007 era
#	(modular X11R7.x) so they cross-compile with the TomTom
#	gcc-3.3.4/glibc-2.3.2 toolchain.  libX11 1.0.x has no xcb
#	dependency, which keeps the dependency tree small.
#
##########################################################################

# Sanity checks

ifeq ($(ROOT),)
    $(error Please, do first : source get_cross_env.sh)
else
    export $(ROOT)
endif

# Speedup compilation (defaults to the number of CPU cores; override
# with `JOBS=-jN` in the environment, like ./docker-build.sh does)
NPROC := $(shell nproc 2>/dev/null || echo 2)
export JOBS ?= -j$(NPROC)

BUSYBOX_VER=1.22.1

export LOGS=$(ROOT)/logs
export SOURCES=$(ROOT)/src
export INITRAMFS_ROOT=$(ROOT)/initramfs
export ARM_ROOT=arm-sysroot
export ARM_SYSROOT=$(ROOT)/$(ARM_ROOT)
export ARM_APPROOT=$(ARM_SYSROOT)/usr
export CONFIGS=$(ROOT)/configs
export TOMDIST=$(ROOT)/opentom_dist
export DOWNLOADS=Downloads

export ARMGCC=gcc-3.3.4_glibc-2.3.2
export CROSS=$(ROOT)/$(ARMGCC)
export T_ARCH=arm-linux
PREFIX=$(CROSS)/arm-linux/sys-root
export CFLAGS=-mlittle-endian -march=armv5te -mtune=arm9tdmi -mshort-load-bytes -fno-omit-frame-pointer -fno-optimize-sibling-calls -mno-thumb-interwork -O2 -I$(ARM_SYSROOT)/usr/include -L$(ARM_SYSROOT)/usr/lib
export CPPFLAGS=-march=armv5te -mtune=arm9tdmi -I$(PREFIX)/include -I$(PREFIX)/usr/include
LDFLAGS=-L$(PREFIX)/lib -L$(ARM_SYSROOT)/usr/lib
COMPILO=$(CROSS)/bin/$(T_ARCH)

export CC=$(T_ARCH)-gcc
export CXX=$(T_ARCH)-g++
export LD=$(T_ARCH)-ld
export NM=$(T_ARCH)-nm -B
export AR=$(T_ARCH)-ar
export AS=$(T_ARCH)-as
export RANLIB=$(T_ARCH)-ranlib
export STRIP=$(T_ARCH)-strip
export OBJCOPY=$(T_ARCH)-objcopy

export CROSS_COMPILE=$(T_ARCH)-
export ARCH=arm

# Stamp files for the X11 stack (avoids re-running configure+make)
STAMP=build/stamps

base: tools ttsystem distrib
	@echo
	@echo "#####################################################################################"
	@echo "# Build of OpenTom Linux base done"
	@echo "#"
	@echo "# Backup your TomTom and copy it onto your SDCARD :"
	@echo "#"
	@echo "#  cp build/ttsystem <dest>; cp -R $(TOMDIST) <dest>/opentom"
	@echo "#"
	@echo "#####################################################################################"
	@echo


ttsystem: build/ttsystem

build/ttsystem: build/initramfs.cpio.gz kernel/arch/arm/boot/zImage
	mkttimage build/initramfs.cpio.gz kernel/arch/arm/boot/zImage >build/ttsystem

build/initramfs.cpio.gz: $(CONFIGS)/initramfs_prepend kernel/arch/arm/boot/zImage initramfs/bin/busybox initramfs/etc/rc
	cp $(CONFIGS)/initramfs_prepend build/cpio_list
	rm -Rf $(INITRAMFS_ROOT)/lib/modules/*
	cd kernel && INSTALL_MOD_PATH=$(INITRAMFS_ROOT)/ make modules_install
	# 3rd pass for new sharedlibs
	install_shared_libs.sh initramfs "$(ARM_ROOT)/lib $(ARM_ROOT)/usr/lib $(CROSS)/$(T_ARCH)/lib"
	chmod u+x kernel/scripts/gen_initramfs_list.sh
	kernel/scripts/gen_initramfs_list.sh -u `id -u` -g `id -g` $(INITRAMFS_ROOT) >>build/cpio_list
	kernel/usr/gen_init_cpio build/cpio_list | gzip -9 >build/initramfs.cpio.gz

kernel/arch/arm/boot/zImage: $(ARM_ROOT) kernel/.config
	mkdir -p $(LOGS)
	cd kernel && make clean && nice -n 19 make $(JOBS) >$(LOGS)/kernel.log 2>&1

kernel/.config: $(DOWNLOADS)/golinux-tt1114405.tar.gz
	cd src && tar xf ../$(DOWNLOADS)/golinux-tt1114405.tar.gz
	ln -s src/linux-s3c24xx kernel
	cd kernel && patch -p1 <$(ROOT)/patchs/kernel_tt1114405_opentom.patch
	cp $(CONFIGS)/kernel_config.no_console kernel/.config

$(ARM_ROOT): $(ARMGCC)/lib
	mkdir -p $(ARM_ROOT)/bin
	cd $(CROSS)/$(T_ARCH)/libc/ && cp -R etc sbin lib usr $(ARM_SYSROOT)/
	#cd $(ARM_ROOT) && find . ! -type d -exec chmod a-w {} \;
	mkdir -p $(ARM_ROOT)/usr/include
	mkdir -p $(ARM_ROOT)/usr/man/man1
	chmod u+w $(ARM_ROOT)/usr/include/asm/*

$(ARMGCC)/lib: $(DOWNLOADS)/toolchain_redhat_gcc-3.3.4_glibc-2.3.2-20060131a.tar.gz
	test -d $(ARMGCC)/lib || { \
		tar xf $(DOWNLOADS)/toolchain_redhat_gcc-3.3.4_glibc-2.3.2-20060131a.tar.gz; \
		cd $(ARMGCC)/arm-linux/ && { \
			mv sys-root sys-root.orig; \
			ln -s sys-root.orig libc; \
			ln -s $(ARM_SYSROOT)/ sys-root; \
		}; \
		cd $(ROOT)/$(ARMGCC)/bin && cat $(CONFIGS)/install_links.txt | while read file; do ln -s $$file; done; \
	}

initramfs/etc/rc:
	mkdir -p initramfs/lib
	cp -Rf src/initramfs_skel/* initramfs
	cp $(ARM_SYSROOT)/lib/libnss_dns.so.2 $(ARM_SYSROOT)/lib/libnss_files.so.2 initramfs/lib
	cd initramfs/lib && find . -type f -exec $(CROSS)/bin/$(STRIP) 2>/dev/null {} \;
	install_shared_libs.sh initramfs "$(ARM_SYSROOT)/lib $(ARM_SYSROOT)/usr/lib $(CROSS)/$(T_ARCH)/lib"
	# 2nd pass for new shared libs
	install_shared_libs.sh initramfs "$(ARM_SYSROOT)/lib $(ARM_SYSROOT)/usr/lib $(CROSS)/../arm-linux/lib"
	cp $(CONFIGS)/etc_rc_file initramfs/etc/rc
	cd initramfs && ln -s etc/rc init


###############
# Busybox
###############

initramfs/bin/busybox: initramfs/etc/rc build/busybox-$(BUSYBOX_VER)/_install/bin/busybox
	cp -R build/busybox-$(BUSYBOX_VER)/_install/* initramfs

build/busybox-$(BUSYBOX_VER)/_install/bin/busybox: build/busybox-$(BUSYBOX_VER) build/busybox-$(BUSYBOX_VER)/.config
	cd build/busybox-$(BUSYBOX_VER) && { \
		make $(JOBS) >$(LOGS)/busybox.log 2>&1 && \
		make install >>$(LOGS)/busybox.log 2>&1 && \
		chrpath -d _install/bin/busybox; \
	}


build/busybox-$(BUSYBOX_VER): $(DOWNLOADS)/busybox-$(BUSYBOX_VER).tar.bz2
	mkdir -p build
	cd build && tar xf ../Downloads/busybox-$(BUSYBOX_VER).tar.bz2

build/busybox-$(BUSYBOX_VER)/.config:
	cd build/busybox-$(BUSYBOX_VER) && { \
		cp $(CONFIGS)/busybox_config.$(T_ARCH) .config; make silentoldconfig; }


#####
# Distrib
#####

distrib: libs apps verif_dist

dropbear: $(TOMDIST)/bin/dropbear
$(TOMDIST)/bin/dropbear: $(DOWNLOADS)/dropbear-2016.74.tar.bz2
	cd build && tar xf ../Downloads/dropbear-2016.74.tar.bz2 && cd dropbear* && { \
		./configure --host=arm-linux --prefix=$(ARM_APPROOT) --disable-lastlog --disable-utmp --disable-utmpx --disable-wtmp --disable-wtmpx --disable-loginfunc --disable-pututline --disable-pututxline --enable-bundled-libtom --disable-syslog --disable-largefile >$(LOGS)/dropbear.log && \
		make $(JOBS) PROGRAMS="dropbear dbclient dropbearkey scp" >>$(LOGS)/dropbear.log && \
		make install PROGRAMS="dropbear dbclient dropbearkey scp" >>$(LOGS)/dropbear.log && \
		cp $(ARM_APPROOT)/bin/dbclient $(TOMDIST)/bin/ssh && \
		cp $(ARM_APPROOT)/bin/dropbearkey $(TOMDIST)/bin && \
		cp $(ARM_APPROOT)/bin/scp $(TOMDIST)/bin && \
		cp $(ARM_APPROOT)/sbin/dropbear $(TOMDIST)/bin; \
	}


########################################################################
# X11 stack (replaces the old Microwindows / nxlib stack)
#
# All packages come from the modular X11R7 releases (2006-2007),
# contemporary with the gcc-3.3.4 toolchain.  They are installed
# into the ARM sysroot ($(ARM_APPROOT)); `verif_dist` later copies
# the shared libraries the device tree actually needs.
#
# The plain header/client packages share one generic rule at the
# bottom of this section; libfontenc, libX11, libXfont, xorg-server
# and JWM have dedicated rules with extra dependencies, flags or
# patches.
########################################################################

# header-only packages and simple client libraries built with the
# generic rule
X11_PKGS =	\
	xproto-7.0.7 xextproto-7.0.2 kbproto-1.0.3 inputproto-1.4.2.1 \
	bigreqsproto-1.0.2 xcmiscproto-1.1.2 resourceproto-1.0.2 \
	fontsproto-2.0.2 renderproto-0.9.2 randrproto-1.2.1 \
	fixesproto-4.0 damageproto-1.1.0 compositeproto-0.3.1 \
	scrnsaverproto-1.1.0 xf86dgaproto-2.0.3 xf86miscproto-0.9.3 \
	xf86vidmodeproto-2.2.2 xf86bigfontproto-1.2.0 xtrans-1.0.3 \
	xineramaproto-1.1.2 videoproto-2.2.2 recordproto-1.13.2 \
	libXau-1.0.3 libXdmcp-1.0.2 \
	libXext-1.0.2 libXrender-0.9.2 libxkbfile-1.0.4

# extra stamp prerequisites per package (dependency graph)
xproto-7.0.7_EXTRADEPS        =
xextproto-7.0.2_EXTRADEPS     =
kbproto-1.0.3_EXTRADEPS       =
inputproto-1.4.2.1_EXTRADEPS  =
bigreqsproto-1.0.2_EXTRADEPS  =
xcmiscproto-1.1.2_EXTRADEPS   =
resourceproto-1.0.2_EXTRADEPS =
fontsproto-2.0.2_EXTRADEPS    =
renderproto-0.9.2_EXTRADEPS   =
randrproto-1.2.1_EXTRADEPS    =
fixesproto-4.0_EXTRADEPS      =
damageproto-1.1.0_EXTRADEPS   =
compositeproto-0.3.1_EXTRADEPS= fixesproto-4.0
scrnsaverproto-1.1.0_EXTRADEPS=
xf86dgaproto-2.0.3_EXTRADEPS  =
xf86miscproto-0.9.3_EXTRADEPS =
xf86vidmodeproto-2.2.2_EXTRADEPS=
xf86bigfontproto-1.2.0_EXTRADEPS=
xineramaproto-1.1.2_EXTRADEPS=
videoproto-2.2.2_EXTRADEPS=
recordproto-1.13.2_EXTRADEPS=
xtrans-1.0.3_EXTRADEPS        = xproto-7.0.7
libXau-1.0.3_EXTRADEPS        = xproto-7.0.7
libXdmcp-1.0.2_EXTRADEPS      = xproto-7.0.7
libXext-1.0.2_EXTRADEPS       = xproto-7.0.7 xextproto-7.0.2 libX11-1.0.3
libXext-1.0.2_EXTRACONF      = --disable-malloc0returnsnull
libXrender-0.9.2_EXTRADEPS    = xproto-7.0.7 renderproto-0.9.2 libX11-1.0.3
libXrender-0.9.2_EXTRACONF   = --disable-malloc0returnsnull
libxkbfile-1.0.4_EXTRADEPS    = xproto-7.0.7 kbproto-1.0.3 libX11-1.0.3

libs: x11_libs tslib sdl fltk13 extra_libs

x11_libs: $(X11_PKGS:%=$(STAMP)/%) $(STAMP)/libX11-1.0.3 $(STAMP)/libXfont-1.2.7

.PHONY: x11_libs xserver jwm

# generic rule for the simple X11 packages
define X11_BUILD
$$(STAMP)/$(1): $$(DOWNLOADS)/$(1).tar.bz2 $$(ARM_ROOT) $$(foreach dep,$(2),$$(STAMP)/$$(dep))
	mkdir -p build $$(STAMP)
	cd build && tar xf ../Downloads/$(1).tar.bz2
	cd build/$(1) && { \
		./configure --prefix=$$(ARM_APPROOT) --host=$$(T_ARCH) $(3) >$$(LOGS)/$(1).log 2>&1 && \
		make $$(JOBS) install >>$$(LOGS)/$(1).log 2>&1; }
	touch $$(STAMP)/$(1)
endef

$(foreach pkg,$(X11_PKGS),$(eval $(call X11_BUILD,$(pkg),$(strip $($(pkg)_EXTRADEPS)),$(strip $($(pkg)_EXTRACONF)))))

# libfontenc: encparse.c includes zlib.h unconditionally, while its
# configure only does a non-fatal AC_CHECK_LIB(z, gzclose) - without
# zlib in the sysroot the build dies deep inside the per-package log.
# Dedicated rule so zlib is built and installed first.
$(STAMP)/libfontenc-1.0.4: $(DOWNLOADS)/libfontenc-1.0.4.tar.bz2 $(ARM_ROOT) \
                $(STAMP)/xproto-7.0.7 $(STAMP)/fontsproto-2.0.2 \
                $(ARM_ROOT)/usr/include/zlib.h
	mkdir -p build $(STAMP)
	cd build && tar xf ../Downloads/libfontenc-1.0.4.tar.bz2
	cd build/libfontenc-1.0.4 && { \
		./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH) >$(LOGS)/libfontenc-1.0.4.log 2>&1 && \
		make $(JOBS) install >>$(LOGS)/libfontenc-1.0.4.log 2>&1; }
	touch $(STAMP)/libfontenc-1.0.4

# libX11: needs the cross patch for the makekeys host utility
$(STAMP)/libX11-1.0.3: $(DOWNLOADS)/libX11-1.0.3.tar.bz2 $(ARM_ROOT) \
		$(STAMP)/xproto-7.0.7 $(STAMP)/xextproto-7.0.2 $(STAMP)/xtrans-1.0.3 \
		$(STAMP)/kbproto-1.0.3 $(STAMP)/inputproto-1.4.2.1 \
		$(STAMP)/bigreqsproto-1.0.2 $(STAMP)/xcmiscproto-1.1.2 \
		$(STAMP)/libXau-1.0.3 $(STAMP)/libXdmcp-1.0.2
	mkdir -p build $(STAMP)
	cd build && tar xf ../Downloads/libX11-1.0.3.tar.bz2
	cd build/libX11-1.0.3 && { \
		patch -p1 <$(ROOT)/patchs/libX11-1.0.3_opentom_cross.patch && \
		ac_cv_func_mmap_fixed_mapped=yes \
		./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH) --disable-malloc0returnsnull >$(LOGS)/libX11.log 2>&1 && \
		make $(JOBS) install >>$(LOGS)/libX11.log 2>&1; }
	touch $(STAMP)/libX11-1.0.3

# libXfont: needs freetype + zlib + fontenc in the sysroot first
$(STAMP)/libXfont-1.2.7: $(DOWNLOADS)/libXfont-1.2.7.tar.bz2 $(ARM_ROOT) \
		$(STAMP)/xproto-7.0.7 $(STAMP)/fontsproto-2.0.2 $(STAMP)/xtrans-1.0.3 \
		$(STAMP)/libfontenc-1.0.4 \
		$(ARM_ROOT)/usr/include/freetype2/freetype/freetype.h \
		$(ARM_ROOT)/usr/include/zlib.h
	mkdir -p build $(STAMP)
	cd build && tar xf ../Downloads/libXfont-1.2.7.tar.bz2
	cd build/libXfont-1.2.7 && { \
		patch -p1 <$(ROOT)/patchs/libXfont-1.2.7_ft_isdigit.patch && \
		./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH) --disable-fontcache >$(LOGS)/libXfont.log 2>&1 && \
		make $(JOBS) install >>$(LOGS)/libXfont.log 2>&1; }
	touch $(STAMP)/libXfont-1.2.7

################
# tslib (touchscreen library; feeds the X server input driver)
################

tslib: $(ARM_APPROOT)/include/tslib.h $(ARM_APPROOT)/lib/pkgconfig/tslib-0.0.pc

$(ARM_APPROOT)/include/tslib.h: $(ARM_ROOT) $(DOWNLOADS)/tslib-1.0.tar.bz2
	cd build && tar xf ../Downloads/tslib-1.0.tar.bz2 && cd tslib-1.0 && { \
		ac_cv_func_malloc_0_nonnull=yes ./autogen.sh >$(LOGS)/tslib.log; \
		./configure --prefix=$(ARM_APPROOT) --host=arm-linux >>$(LOGS)/tslib.log; \
		mv config.h temp ; grep -v rpl_malloc >config.h <temp ; rm temp; \
		make $(JOBS) install >>$(LOGS)/tslib.log 2>&1 ; \
	}

# xorg-server's configure looks for the pkg-config module "tslib-0.0",
# but tslib 1.0 installs "tslib.pc" -> provide the alias
$(ARM_APPROOT)/lib/pkgconfig/tslib-0.0.pc: $(ARM_APPROOT)/include/tslib.h
	cp $(ARM_APPROOT)/lib/pkgconfig/tslib.pc $(ARM_APPROOT)/lib/pkgconfig/tslib-0.0.pc

################
# X server: KDrive Xfbdev from xorg-server 1.3.0.0
#
# - --enable-tslib: touchscreen input through tslib (uses the
#   TSLIB_* environment variables set by start.sh, including the
#   /etc/pointercal calibration written by ts_calibrate).
# - the OpenTom patch (patchs/xorg-server-1.3.0.0_opentom.patch)
#   makes the server run on kernels without VT support (the TomTom
#   Barcelona kernel has CONFIG_VT disabled) and makes the tslib
#   driver the primary mouse driver.
# - the sed disables Xephyr: upstream 1.3.0.0 decides to build it
#   purely on pkg-config availability, and our sysroot satisfies
#   that check by accident.
# - the second sed defuses the AC_CHECK_FILE cross-guard for the
#   sgml defs.ent doc file: it is fatal when cross compiling, and
#   the docs are not built anyway (BUILDDOCS defaults to no).
################

xserver: $(ARM_APPROOT)/bin/Xfbdev

$(ARM_APPROOT)/bin/Xfbdev: $(DOWNLOADS)/xorg-server-1.3.0.0.tar.bz2 \
		$(ARM_ROOT) \
		$(STAMP)/libX11-1.0.3 $(STAMP)/libXext-1.0.2 $(STAMP)/libXrender-0.9.2 \
		$(STAMP)/libXau-1.0.3 $(STAMP)/libXdmcp-1.0.2 \
		$(STAMP)/fontsproto-2.0.2 $(STAMP)/renderproto-0.9.2 $(STAMP)/randrproto-1.2.1 \
		$(STAMP)/fixesproto-4.0 $(STAMP)/damageproto-1.1.0 $(STAMP)/compositeproto-0.3.1 \
		$(STAMP)/xcmiscproto-1.1.2 $(STAMP)/bigreqsproto-1.0.2 $(STAMP)/resourceproto-1.0.2 \
		$(STAMP)/scrnsaverproto-1.1.0 $(STAMP)/xf86dgaproto-2.0.3 $(STAMP)/xf86miscproto-0.9.3 \
		$(STAMP)/xf86vidmodeproto-2.2.2 $(STAMP)/xf86bigfontproto-1.2.0 \
		$(STAMP)/inputproto-1.4.2.1 $(STAMP)/kbproto-1.0.3 $(STAMP)/xextproto-7.0.2 \
		$(STAMP)/xineramaproto-1.1.2 $(STAMP)/videoproto-2.2.2 \
		$(STAMP)/recordproto-1.13.2 \
		$(STAMP)/xproto-7.0.7 $(STAMP)/xtrans-1.0.3 $(STAMP)/libfontenc-1.0.4 \
		$(STAMP)/libxkbfile-1.0.4 \
		$(STAMP)/libXfont-1.2.7 \
		$(ARM_APPROOT)/lib/pkgconfig/tslib-0.0.pc \
		$(ARM_ROOT)/usr/include/freetype2/freetype/freetype.h \
		$(ARM_ROOT)/usr/include/zlib.h
	mkdir -p build $(STAMP)
	cd build && tar xf ../Downloads/xorg-server-1.3.0.0.tar.bz2
	cd build/xorg-server-1.3.0.0 && { \
		patch -p1 <$(ROOT)/patchs/xorg-server-1.3.0.0_opentom.patch && \
		sed -i 's/xephyr="yes"/xephyr="no"/' configure && \
		sed -i 's/test "$$cross_compiling" = yes \&\&/false \&\&/' configure && \
		./configure --prefix=$(ARM_APPROOT) --host=arm-linux \
			--enable-kdrive --enable-tslib \
			--disable-xorg --disable-xnest --disable-xvfb --disable-dmx \
			--disable-xwin --disable-xephyr --disable-xsdl --disable-xorgcfg \
			--disable-xprint --disable-dri --disable-glx \
			--disable-xv --disable-xvmc --disable-dga \
			--disable-xtrap --disable-record --disable-xinerama \
			--disable-composite --disable-xace --disable-xcsecurity \
			--disable-appgroup --disable-xevie --disable-cup --disable-evi \
			--disable-multibuffer --disable-fontcache --disable-xf86bigfont \
			--disable-screensaver --disable-install-setuid \
			--with-default-font-path=/mnt/sdcard/opentom/fonts/misc \
			>$(LOGS)/xserver.log 2>&1 && \
		make $(JOBS) install >>$(LOGS)/xserver.log 2>&1; }
	touch $(STAMP)/xorg-server-1.3.0.0

################
# JWM window manager (replaces nanowm + nxmenu)
################

jwm: $(ARM_APPROOT)/bin/jwm

$(ARM_APPROOT)/bin/jwm: $(DOWNLOADS)/jwm-2.3.7.tar.xz \
		$(ARM_ROOT) $(STAMP)/libX11-1.0.3 $(STAMP)/libXext-1.0.2 $(STAMP)/libXrender-0.9.2
	mkdir -p build
	cd build && tar xf ../Downloads/jwm-2.3.7.tar.xz
	cd build/jwm-2.3.7 && { \
		CFLAGS="$(CFLAGS) -std=gnu99" \
		./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH) \
			--sysconfdir=$(ARM_APPROOT)/etc \
			--x-includes=$(ARM_SYSROOT)/usr/include \
			--x-libraries=$(ARM_SYSROOT)/usr/lib \
			--disable-xft --disable-fribidi --disable-nls \
			--disable-xpm --disable-jpeg --disable-png \
			--disable-cairo --disable-rsvg --disable-xinerama \
			>$(LOGS)/jwm.log 2>&1 && \
		make $(JOBS) >>$(LOGS)/jwm.log 2>&1 && \
		make install >>$(LOGS)/jwm.log 2>&1; }

################
# Libs
################

extra_libs: sdl_mixer sdl_image sdl_ttf libmad glib1 glib2 bluez-libs curl libid3tag expat

sdl: $(ARM_ROOT)/usr/include/SDL/SDL.h
$(ARM_ROOT)/usr/include/SDL/SDL.h: $(DOWNLOADS)/SDL-1.2.15.tar.gz $(STAMP)/libXext-1.0.2
	cd build && tar xf ../Downloads/SDL-1.2.15.tar.gz && cd SDL-1.2.15 && { \
		./configure --prefix=$(ARM_APPROOT) --host=arm-linux --disable-joystick --disable-cdrom --disable-alsa --disable-esd --disable-pulseaudio --disable-arts --disable-nas --disable-diskaudio --disable-mintaudio --disable-nasm --disable-altivec --disable-ipod --disable-dga --disable-video-x11-vm --disable-video-x11-xv --disable-video-x11-xme --disable-video-x11-xrandr --disable-video-photon --disable-video-carbon --disable-cocoa --disable-ps2gs  --disable-ps3  --disable-ggi  --disable-svga  --disable-vgl  --disable-wscons --disable-video-aalib --disable-video-directfb --disable-video-caca --disable-video-qtopia --disable-video-picogui --disable-video-xbios --disable-video-gem --disable-video-opengl --disable-osmesa-shared --disable-screensaver --disable-directx --disable-atari-ldg  --enable-video-x11 --disable-video-fbcon >$(LOGS)/sdl.log; \
		make $(JOBS) install >>$(LOGS)/sdl.log 2>&1 ; \
	}

freetype2: $(ARM_ROOT)/usr/include/freetype2/freetype/freetype.h
$(ARM_ROOT)/usr/include/freetype2/freetype/freetype.h: $(DOWNLOADS)/freetype-2.3.12.tar.gz
	cd build && tar xf ../Downloads/freetype-2.3.12.tar.gz && cd freetype-2.3.12 && { \
			./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH) >$(LOGS)/freetype2.log 2>&1; \
			make $(JOBS) install >>$(LOGS)/freetype2.log 2>&1; \
	}

sdl_mixer: $(ARM_ROOT)/usr/include/SDL/SDL_mixer.h
$(ARM_ROOT)/usr/include/SDL/SDL_mixer.h: $(DOWNLOADS)/SDL_mixer-1.2.12.tar.gz $(ARM_ROOT)/usr/include/SDL/SDL.h
	cd build && { \
		tar xf ../Downloads/SDL_mixer-1.2.12.tar.gz && cd SDL_mixer* && { \
			./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH) --disable-music-mod --disable-smpegtest --disable-music-mp3 --enable-music-mp3-mad-gpl >$(LOGS)/SDL_mixer.log; \
			make $(JOBS) install >>$(LOGS)/SDL_mixer.log 2>&1; \
		} \
	}

sdl_image: $(ARM_ROOT)/usr/include/SDL/SDL_image.h
$(ARM_ROOT)/usr/include/SDL/SDL_image.h: $(DOWNLOADS)/SDL_image-1.2.12.tar.gz $(ARM_ROOT)/usr/include/SDL/SDL.h
	cd build && { \
		tar xf ../Downloads/SDL_image-1.2.12.tar.gz && cd SDL_image* && { \
			patch -p1 <../../patchs/SDL_image_opentom.patch; \
			./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH) >$(LOGS)/SDL_images.log; \
			make $(JOBS) install >>$(LOGS)/SDL_images.log 2>&1; \
		} \
	}

sdl_ttf: $(ARM_ROOT)/usr/include/SDL/SDL_ttf.h
$(ARM_ROOT)/usr/include/SDL/SDL_ttf.h: $(DOWNLOADS)/SDL_ttf-2.0.11.tar.gz
	cd build && { \
                tar xf ../Downloads/SDL_ttf-2.0.11.tar.gz && cd SDL_ttf* && { \
                        ./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH) >$(LOGS)/SDL_ttf.log; \
                        make $(JOBS) install >>$(LOGS)/SDL_ttf.log; \
                } \
        }

libmad: $(ARM_ROOT)/usr/include/mad.h
$(ARM_ROOT)/usr/include/mad.h: $(DOWNLOADS)/libmad-0.15.1b.tar.gz
	cd build && { \
		tar xf ../Downloads/libmad-0.15.1b.tar.gz && cd libmad* && { \
			./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH) >$(LOGS)/libmad.log; \
			make $(JOBS) install >>$(LOGS)/libmad.log 2>&1; \
		} \
	}

libjpeg: $(ARM_ROOT)/usr/include/jpeglib.h
$(ARM_ROOT)/usr/include/jpeglib.h: $(DOWNLOADS)/libjpeg-6b.tar.gz $(ARM_ROOT)
	cd build && tar xf ../Downloads/libjpeg-6b.tar.gz && cd libjpeg-6b && { \
		./configure --prefix=$(ARM_APPROOT) --host=arm-linux --enable-shared --enable-static >$(LOGS)/libjpeg.log; \
		make $(JOBS) install >>$(LOGS)/jpeglib.log 2>&1 ; \
	}

libpng: $(ARM_ROOT)/usr/include/png.h
$(ARM_ROOT)/usr/include/png.h: $(DOWNLOADS)/libpng-1.6.28.tar.gz
	cd build && tar xf ../Downloads/libpng-1.6.28.tar.gz && cd libpng-1.6.28 && { \
		./configure --prefix=$(ARM_APPROOT) --host=arm-linux --enable-shared --enable-static >$(LOGS)/libpng.log; \
		make $(JOBS) install >>$(LOGS)/libpng.log 2>&1 ; \
	}

zlib: $(ARM_ROOT)/usr/include/zlib.h
$(ARM_ROOT)/usr/include/zlib.h: $(DOWNLOADS)/zlib-1.2.11.tar.gz $(ARM_ROOT)
	cd build && tar xf ../Downloads/zlib-1.2.11.tar.gz && cd zlib-1.2.11 && { \
		LDSHARED="$(T_ARCH)-gcc -shared -Wl,-soname,libz.so.1" ./configure --shared --prefix=$(ARM_APPROOT) >$(LOGS)/zlib.log; \
		make $(JOBS) install >>$(LOGS)/zlib.log 2>&1 ; \
	}

# The OpenTom touch-UI patch is applied with -l (ignore whitespace):
# its context lines carry slightly different leading whitespace than
# the pristine FLTK tree, which patch(1) would otherwise reject.
fltk13: $(ARM_ROOT)/usr/include/FL/Fl.H
$(ARM_ROOT)/usr/include/FL/Fl.H: $(DOWNLOADS)/fltk-1.3.2-source.tar.gz $(STAMP)/libXext-1.0.2
	if ! test -x /usr/bin/fluid; then \
		echo You need Fluid on you system to build FLTK\(arm\); \
		false; \
	fi
	cd build && { \
		if ! test -d fltk-1.3.2*; then \
			tar xf ../Downloads/fltk-1.3.2-source.tar.gz && cd fltk-1.3.2 && { \
				patch -p1 -l <../../patchs/fltk-1.3.2_opentom_x11.patch; \
				mogrify -resize 50% test/pixmaps/black*.xbm test/pixmaps/white*.xbm; \
				./configure --prefix=$(ARM_SYSROOT)/usr --host=arm-linux \
					--enable-shared --disable-gl --disable-xft --disable-xdbe \
					--disable-xinerama --disable-largefile --with-x \
					--x-includes=$(ARM_SYSROOT)/usr/include \
					--x-libraries=$(ARM_SYSROOT)/usr/lib \
					>$(LOGS)/fltk13.log 2>&1; \
				sed 's_\.\./fluid/fluid$$(EXEEXT).-c_fluid -c_' <test/Makefile >tmp.txt; mv tmp.txt test/Makefile; \
			}; \
			cd ..; \
		fi; \
		cd fltk-1.3.2* && make $(JOBS) install >>$(LOGS)/fltk13.log 2>&1; \
		rm -f $(ARM_APPROOT)/bin/fluid; \
	}

glib1: $(ARM_ROOT)/usr/include/glib-1.2
$(ARM_ROOT)/usr/include/glib-1.2: $(DOWNLOADS)/glib-1.2.10.tar.gz
	chmod 755 $(ARM_APPROOT)/info/dir
	cd build && { \
		tar xf ../Downloads/glib-1.2.10.tar.gz && cd glib-1.2.10 && { \
			patch -p1 <../../patchs/glib-1.2.10_ready2make_arm.patch; \
			patch -p1 <../../patchs/glib-1.2.10_pretty_function.patch; \
			make $(JOBS) >$(LOGS)/glib1.log 2>&1; \
			make install >>$(LOGS)/glib1.log; \
		}; \
	}

glib2: $(ARM_ROOT)/usr/include/glib-2.0
$(ARM_ROOT)/usr/include/glib-2.0: $(DOWNLOADS)/glib-2.14.6.tar.gz
	cd build && { \
		tar xf ../Downloads/glib-2.14.6.tar.gz && cd glib-2.14.6 && { \
			cp $(CONFIGS)/glib2_config.cache_arm-linux config.cache; \
			CFLAGS="" LDFLAGS="" CXXFLAGS="" CPPFLAGS="" ./configure --prefix=$(ARM_APPROOT) --host=arm-linux --cache-file=config.cache >$(LOGS)/glib2.log && \
			make $(JOBS) install >>$(LOGS)/glib2.log; \
		}; \
	}

bluez-libs: $(ARM_ROOT)/usr/include/bluetooth/hci.h
$(ARM_ROOT)/usr/include/bluetooth/hci.h: $(DOWNLOADS)/bluez-libs-2.15-tt350126.tar.gz
	cd build && { \
		tar xf ../Downloads/bluez-libs-2.15-tt350126.tar.gz && cd bluez-libs* && { \
			./configure --prefix=$(ARM_SYSROOT)/usr --host=arm-linux >$(LOGS)/bluez-libs.log; \
			make $(JOBS) install >>$(LOGS)/bluez-libs.log; \
		} \
	}

curl: $(ARM_ROOT)/usr/include/curl/curl.h
$(ARM_ROOT)/usr/include/curl/curl.h: $(DOWNLOADS)/curl-7.51.0.tar.gz
	cd build && { \
		tar xf ../Downloads/curl-7.51.0.tar.gz && cd curl-7.51.0 && { \
			./configure --prefix=$(ARM_APPROOT) --host=arm-linux >$(LOGS)/curl.log; \
			make $(JOBS) install >>$(LOGS)/curl.log; \
		} \
	}

libid3tag: $(ARM_ROOT)/usr/include/id3tag.h
$(ARM_ROOT)/usr/include/id3tag.h: $(DOWNLOADS)/libid3tag-0.15.1b.tar.gz
	cd build && { \
                tar xf ../Downloads/libid3tag-0.15.1b.tar.gz && cd libid3tag-0.15.1b && { \
			./configure --prefix=$(ARM_APPROOT) --host=arm-linux >$(LOGS)/libid3tag.log; \
                        make $(JOBS) install >>$(LOGS)/libid3tag.log; \
                } \
        }

expat: $(ARM_ROOT)/usr/include/expat.h
$(ARM_ROOT)/usr/include/expat.h: $(DOWNLOADS)/expat-2.1.0.tar.gz
	cd build && tar xf ../Downloads/expat-2.1.0.tar.gz && cd expat-2.1.0 && { \
                ./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH); \
                make $(JOBS) install >$(LOGS)/libexpat.log 2>&1; \
        }


################
# Apps and Tools
################

tools:
	make -C src/tools install
	make $(ARMGCC)/lib


apps: $(TOMDIST) tool_apps dropbear
	make -C applications install

$(TOMDIST): $(ARM_APPROOT)/bin/Xfbdev $(ARM_APPROOT)/bin/jwm build/stamps/fonts
	mkdir -p $(TOMDIST)
	mkdir -p $(TOMDIST)/logs
	cp -R src/opentom_skel/. $(TOMDIST)/
	cp $(ARM_APPROOT)/bin/Xfbdev $(TOMDIST)/bin
	cp $(ARM_APPROOT)/bin/jwm $(TOMDIST)/bin
	mkdir -p $(TOMDIST)/lib/ts/
	cp -R $(ARM_SYSROOT)/usr/lib/ts/*.so $(TOMDIST)/lib/ts/
	cp $(ARM_SYSROOT)/usr/bin/ts_calibrate $(ARM_SYSROOT)/usr/bin/ts_test  $(TOMDIST)/bin

# X11 core bitmap fonts: subset the ISO10646-1 BDF sources from the
# upstream X11 font packages into fonts/misc (classic misc font set,
# .bdf.gz, plus helvetica/courier/times family rows for FLTK)
build/stamps/fonts: $(DOWNLOADS)/font-misc-misc-1.0.0.tar.bz2 $(DOWNLOADS)/font-cursor-misc-1.0.0.tar.bz2
	mkdir -p build/stamps $(TOMDIST)
	python3 src/tools/subset_fonts.py $(TOMDIST)/fonts/misc \
		$(DOWNLOADS)/font-misc-misc-1.0.0.tar.bz2 \
		$(DOWNLOADS)/font-cursor-misc-1.0.0.tar.bz2
	touch build/stamps/fonts

tool_apps: csrinit bluez-utils pppd

csrinit: $(TOMDIST)/bin/csrinit
$(TOMDIST)/bin/csrinit: $(DOWNLOADS)/csrinit-tt531604.tar.gz
	cd build && { \
		tar xf ../Downloads/csrinit-tt531604.tar.gz; \
		cd csrinit && patch -p1 <../../patchs/csrinit_lowTX.patch && arm-linux-gcc -o $(TOMDIST)/bin/csrinit -DSUPPORT_USB *.c -lusb; \
	}

bluez-utils: $(ARM_ROOT)/usr/bin/rfcomm
$(ARM_ROOT)/usr/bin/rfcomm: $(DOWNLOADS)/bluez-utils-2.15.tar.gz $(ARM_ROOT)/usr/include/bluetooth/hci.h
	cd build && { \
		tar xf ../Downloads/bluez-utils-2.15.tar.gz; \
		cd bluez-utils-2.15 && { \
			./configure --prefix=$(ARM_APPROOT) --host=arm-linux; \
			make install; \
		} >$(LOGS)/bluez-utils.log 2>&1; \
	}
	cp $(ARM_APPROOT)/bin/rfcomm $(TOMDIST)/bin
	cp $(ARM_APPROOT)/sbin/hciconfig $(TOMDIST)/bin
	cp $(ARM_APPROOT)/sbin/hciattach $(TOMDIST)/bin

pppd: $(TOMDIST)/bin/pppd
$(TOMDIST)/bin/pppd: $(DOWNLOADS)/ppp-2.4.7.tar.gz
	cd build && tar xf ../Downloads/ppp-2.4.7.tar.gz && cd ppp-2.4.7 && { \
		patch -p1 <../../patchs/ppp-2.4.7_opentom.patch && \
		./configure --prefix=$(ARM_APPROOT) --host=$(T_ARCH) >$(LOGS)/ppp.log && \
		make -C pppd $(JOBS) install >>$(LOGS)/ppp.log && \
		cp $(ARM_APPROOT)/sbin/pppd $(TOMDIST)/bin/pppd; \
	}


verif_dist:
	rm -f $(TOMDIST)/lib/* || echo ok
	libcount=0 ; while [ $$libcount -lt `find $(TOMDIST)/lib | wc -l` ] ; do \
		libcount=`find $(TOMDIST)/lib | wc -l` ; \
		install_shared_libs.sh $(TOMDIST) "$(ARM_SYSROOT)/lib $(ARM_SYSROOT)/usr/lib $(CROSS)/$(T_ARCH)/lib" ; \
	done
	cd $(TOMDIST) && find . -type f -exec $(STRIP) 2>/dev/null {} \;


extract_initramfs:
	mkdir -p /tmp/initramfs
	cd /tmp/initramfs && { sudo rm -Rf /tmp/initramfs/*; gunzip -c $(ROOT)/build/initramfs.cpio.gz | sudo cpio -i; }

clean_all:
	make -C applications clean_all
	cd kernel && make mrproper
	rm -Rf build initramfs arm-sysroot $(TOMDIST)
	rm -f $(LOGS)/*


Downloads/%:
	mkdir -p Downloads
	get_source.sh $*

help:
	@echo "Usage: make <target>"
	@echo ""
	@echo "Where <target> can be :"
	@echo `grep : Makefile  | cut -f1 -d: | grep -v \( | grep -v build | grep -v \# | grep -v kernel | grep -v echo | grep -v initramfs | xargs`
