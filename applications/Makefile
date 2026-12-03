#####################################################################
# OpenTom dist applications builder Makefile
#
#	version: 0.3 (X11/JWM experiment)
#
#	http://opentom.free.fr
#
#	Modernised for Docker + GitHub Actions (see README.md).
#	The Nano-X-native applications (nxmenu, nxterminal,
#	nanobrick, nxtetravex, pixil keyboard, ...) have been
#	removed together with the NanoWindows stack; the FLTK and
#	SDL applications are built against the real X11 libraries.
#	JWM's root menu + tray replaces nxmenu.
#
######################################################################

# Check that get_cross_env.sh have been sourced
ifeq ($(ROOT),)
	echo Please, do first : source get_cross_env.sh
endif


TMP=/tmp
export APPS_ROOT=$(ROOT)/applications
export LOGS=$(APPS_ROOT)/logs

APPS=	tools flxplorer imgv
CLEAN_APPS= $(APPS:%=clean-%)


.PHONY: $(APPS)
.PHONY: $(CLEAN_APPS)

install: $(APPS)

clean: $(CLEAN_APPS)

$(APPS):
	make -C src/$@ install

$(CLEAN_APPS):
	make -C src/$(@:clean-%=%) clean

patch-%:
	$(eval NAME :=$(@:patch-%=%))
	$(eval ONAME :=$(NAME).original)
	make Downloads/$(@:patch-%=%)*
	make -C build/$(NAME) clean || echo ok
	if ! test -d build/$(ONAME); then  cd $(TMP); { \
			if ! tar xf $(APPS_ROOT)/Downloads/$(NAME)*; then unzip $(APPS_ROOT)/Downloads/$(NAME)*; fi; \
		}; \
		mv $(TMP)/$(NAME) $(APPS_ROOT)/build/$(ONAME); \
	fi
	mkdir -p build
	cd build && diff -rupN $(ONAME) $(NAME) >../patchs/$(NAME)_$(shell date +%y%m%d%k%M).patch

clean_duplicate_patchs:
	#
	# Type this line to remove duplicated patchs
	#
	@echo 'for a in `ls patchs/* | sort -r`; do for b in `ls patchs/* | sort -r`; do if [ "$$a" != "$$b" ]; then if diff -q "$$a" "$$b" >/dev/null 2>&1; then echo removing $$b ; rm "$$b"; break; fi fi done done'
	# To remove empty generated patchs
	@echo 'for f in patchs/*; do s=`cat $$f | wc -l`; if [ "$$s" == "0" ]; then echo removing empty patch $$f; rm "$$f"; fi done'
	#

clean_all:
	rm -Rf build/*
	make clean

Downloads/%:
	mkdir -p Downloads
	mkdir -p logs
	get_source.sh $(@:Downloads/%=%)
