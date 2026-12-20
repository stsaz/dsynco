# dsynco build rules

ROOT := ..
DSYNCO_DIR := $(ROOT)/dsynco
FFBASE_DIR := $(ROOT)/ffbase
FFSYS_DIR := $(ROOT)/ffsys

include $(FFBASE_DIR)/conf.mk

CFLAGS += -MMD -MP \
	-I$(DSYNCO_DIR)/src -I$(FFSYS_DIR) -I$(FFBASE_DIR) \
	-DFFBASE_HAVE_FFERR_STR -DFFBASE_MEM_ASSERT \
	-Wall -Wextra -Wno-unused-parameter -Wno-multichar -Wno-typedef-redefinition \
	-fPIC \
	-g
ifeq "$(DEBUG)" "1"
	CFLAGS += -O0 -DFF_DEBUG -Werror
else
	CFLAGS += -O3 -fno-strict-aliasing -fvisibility=hidden
endif
ifeq "$(ASAN)" "1"
	CFLAGS += -fsanitize=address
	LINKFLAGS += -fsanitize=address
endif
CXXFLAGS := -std=gnu++98 $(CFLAGS)
CFLAGS := -std=c99 $(CFLAGS)
ifeq "$(OS)" "windows"
	LINKFLAGS += -lws2_32
endif
LINKXXFLAGS := $(LINKFLAGS) -static-libgcc
ifeq "$(OS)" "windows"
	# remove runtime dependency on both libstdc++-6.dll and libwinpthread-1.dll
	LINKXXFLAGS += -Wl,-Bstatic
else
	LINKXXFLAGS += -static-libstdc++
endif
LINK_DL :=
ifeq "$(OS)" "linux"
	LINK_DL := -ldl
endif

default: build
ifneq "$(DEBUG)" "1"
	$(SUBMAKE) strip-debug
endif
	$(SUBMAKE) app

_:=
ifeq "$(OS)" "windows"
	EXE_COFF := exe.coff
endif
exe.coff: $(DSYNCO_DIR)/res/exe.rc \
		$(DSYNCO_DIR)/res/dsynco.ico \
		$(DSYNCO_DIR)/res/exe.manifest
	$(WINDRES) $< $@

-include $(wildcard *.d)

include $(DSYNCO_DIR)/src/core/Makefile
include $(DSYNCO_DIR)/src/cli/Makefile
include $(DSYNCO_DIR)/src/gui/Makefile

build: $(CLI_EXE) $(GUI_EXE)

strip-debug: $(addsuffix .debug, libdsynco.$(SO) $(CLI_EXE) $(GUI_EXE))
%.debug: %
	$(OBJCOPY) --only-keep-debug $< $@
	$(STRIP) $<
	$(OBJCOPY) --add-gnu-debuglink=$@ $<
	touch $@

clean:
	$(RM) *.o


%.$(SO): %.o
	$(LINK) -shared $+ $(LINKFLAGS) -o $@

test: test.o
	$(LINK) $+ $(LINKFLAGS) -o $@


# copy files to app directory
APP_DIR := dsynco-0
app:
	$(MKDIR) $(APP_DIR)
	$(CP) $(CLI_EXE) libdsynco.$(SO) \
		$(DSYNCO_DIR)/README.md \
		$(APP_DIR)
	$(SUBMAKE) gui-app


# package
PKG_VER := $(DS_VER)
PKG_ARCH := $(CPU)
ifeq "$(OS)" "linux"
	ifeq "$(CPU)" "amd64"
		PKG_ARCH := x86_64
	endif
else ifeq "$(OS)" "windows"
	PKG_ARCH := x64
endif
PKG_PACKER := tar -c --owner=0 --group=0 --numeric-owner -v --zstd -f
PKG_EXT := tar.zst
ifeq "$(OS)" "windows"
	PKG_PACKER := zip -r -v
	PKG_EXT := zip
endif

PKG_NAME := dsynco-$(PKG_VER)-$(OS)-$(PKG_ARCH).$(PKG_EXT)
$(PKG_NAME): $(APP_DIR)
	$(PKG_PACKER) $@ $<
package: $(PKG_NAME)

PKG_DEBUG_NAME := dsynco-$(PKG_VER)-$(OS)-$(PKG_ARCH)-debug.$(PKG_EXT)
$(PKG_DEBUG_NAME):
	$(PKG_PACKER) $@ *.debug
package-debug: $(PKG_DEBUG_NAME)

INST_ROOT := install-root

PKG_DEB := dsynco_$(PKG_VER)_$(CPU).deb
deb: $(PKG_DEB)
$(PKG_DEB): $(INST_ROOT) $(DSYNCO_DIR)/installer/deb/control
	mkdir -p $(INST_ROOT)/DEBIAN
	sed -e "s/__DSYNCO_VERSION__/$(PKG_VER)/" \
		-e "s/__ARCH__/$(CPU)/" \
		$(DSYNCO_DIR)/installer/deb/control > $(INST_ROOT)/DEBIAN/control
	dpkg-deb -v --build $(INST_ROOT) $@
	rm -rf $(INST_ROOT)/DEBIAN

rpm: $(INST_ROOT) $(DSYNCO_DIR)/installer/rpm/nfpm.yaml
	sed -e "s/__DSYNCO_VERSION__/$(PKG_VER)/" \
		-e "s/__ARCH__/$(PKG_ARCH)/" \
		$(DSYNCO_DIR)/installer/rpm/nfpm.yaml > $(INST_ROOT)/nfpm.yaml
	cd $(INST_ROOT) && nfpm pkg --config nfpm.yaml --packager rpm --target ..
	rm $(INST_ROOT)/nfpm.yaml

$(INST_ROOT): $(APP_DIR)
	mkdir -p \
		$@/opt \
		$@/usr/bin \
		$@/usr/share/applications \
		$@/usr/share/bash-completion/completions \
		$@/usr/share/icons/hicolor/scalable/apps
	cp -arv $(APP_DIR) $@/opt/
	ln -sf /opt/dsynco-0/dsynco $@/usr/bin/dsynco
	ln -sf /opt/dsynco-0/dsynco-gui $@/usr/bin/dsynco-gui
	cp -av $(DSYNCO_DIR)/res/dsynco.desktop $@/usr/share/applications/
	cp -av $(DSYNCO_DIR)/res/dsynco.svg $@/usr/share/icons/hicolor/scalable/apps/
ifeq "$(CPU)" "amd64"
	./dsynco-0/dsynco __bash_completion > $@/usr/share/bash-completion/completions/dsynco
endif

release: default
	$(SUBMAKE) package
	$(SUBMAKE) package-debug
ifeq "$(OS)" "linux"
	$(SUBMAKE) deb
	$(SUBMAKE) rpm
endif
