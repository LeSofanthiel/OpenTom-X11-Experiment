TOOLS=	espeakdsp dogfeed flkill flmessage \
	power_button editor fonts flchoose

all: $(TOOLS)

install: $(TOOLS)
	cp $(TOOLS) $(TOMDIST)/bin

clean:
	rm -f $(TOOLS)

%: %.c
	$(CC) -o $@ -I$(ROOT)/kernel/include $@.c

%: %.cxx
	$(CXX) -o $@ $@.cxx -lfltk -lfltk_images
