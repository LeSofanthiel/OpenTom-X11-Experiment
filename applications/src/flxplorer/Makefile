NAME=flxplorer

install: $(NAME)
	cp $(NAME) $(TOMDIST)/bin

$(NAME): $(NAME).cxx
	$(CXX) -o $@ $(NAME).cxx -L$(ARM_SYSROOT)/usr/lib -lfltk
	$(STRIP) $@

clean:
	rm -f $(NAME) *.o
