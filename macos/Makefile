# SPDX-License-Identifier: GPL-2.0-only
# Builds the SpliX `rastertoqpdl` CUPS filter as a universal (arm64 + x86_64)
# macOS binary, with JBIG support linked statically from JBIG-KIT.
#
# Also builds the small launcher of the AirPrint bridge (macos/airprint/launcher.c), signed the
# same way, so that macOS can attribute the bridge's background service to the project.
#
# Usage:  make -C macos            -> build/rastertoqpdl, build/splix-airprint-launcher
#         make -C macos clean

TOP        := $(abspath $(CURDIR)/..)
SPLIX      := $(TOP)/third_party/splix-2.0.1
JBIG       := $(TOP)/third_party/jbigkit-2.1/libjbig
BUILD      := $(TOP)/build
ARCHS      ?= -arch arm64 -arch x86_64
MINOS      ?= -mmacosx-version-min=12.0
THREADS    ?= 2
# Developer ID Application identity for notarizable builds; "-" = ad-hoc (local/CI builds).
SIGN_ID    ?= -
CACHESIZE  ?= 30

CXX        := clang++
CC         := clang
COMMON     := $(ARCHS) $(MINOS) -O2 -fvisibility=hidden -Wno-deprecated-declarations
CXXFLAGS   := $(COMMON) -std=gnu++14 -I$(SPLIX)/include -I$(JBIG) \
              -DTHREADS=$(THREADS) -DCACHESIZE=$(CACHESIZE)
CFLAGS     := $(COMMON) -I$(JBIG)
LDFLAGS    := $(ARCHS) $(MINOS) -lcups -lcupsimage -lpthread

SPLIX_SRCS := $(filter-out $(SPLIX)/src/pstoqpdl.cpp,$(wildcard $(SPLIX)/src/*.cpp))
JBIG_SRCS  := $(JBIG)/jbig85.c $(JBIG)/jbig_ar.c
OBJS       := $(patsubst $(SPLIX)/src/%.cpp,$(BUILD)/obj/%.o,$(SPLIX_SRCS)) \
              $(patsubst $(JBIG)/%.c,$(BUILD)/obj/%.o,$(JBIG_SRCS))

LAUNCHER   := $(BUILD)/splix-airprint-launcher

# Fixes to SpliX, applied at build time to copies under build/src so that third_party/ stays
# as upstream shipped it: macos/patches/<file>.cpp.patch patches src/<file>.cpp.
PATCHES      := $(wildcard $(TOP)/macos/patches/*.cpp.patch)
PATCHED_OBJS := $(patsubst $(TOP)/macos/patches/%.cpp.patch,$(BUILD)/obj/%.o,$(PATCHES))

all: $(BUILD)/rastertoqpdl $(LAUNCHER)

$(BUILD)/src/%.cpp: $(SPLIX)/src/%.cpp $(TOP)/macos/patches/%.cpp.patch
	@mkdir -p $(dir $@)
	patch --quiet --forward -o $@ $< $(TOP)/macos/patches/$*.cpp.patch

$(PATCHED_OBJS): $(BUILD)/obj/%.o: $(BUILD)/src/%.cpp
	@mkdir -p $(dir $@)
	$(CXX) $(CXXFLAGS) -c $< -o $@

$(BUILD)/obj/%.o: $(SPLIX)/src/%.cpp
	@mkdir -p $(dir $@)
	$(CXX) $(CXXFLAGS) -c $< -o $@

$(BUILD)/obj/%.o: $(JBIG)/%.c
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUILD)/rastertoqpdl: $(OBJS)
	$(CXX) $(LDFLAGS) $^ -o $@
	if [ "$(SIGN_ID)" = "-" ]; then codesign --force --sign - --identifier org.splix.rastertoqpdl $@; \
	else codesign --force --sign "$(SIGN_ID)" --options runtime --timestamp --identifier org.splix.rastertoqpdl $@; fi

$(LAUNCHER): $(TOP)/macos/airprint/launcher.c
	@mkdir -p $(BUILD)
	$(CC) $(COMMON) -Wall -Wextra $< -o $@
	if [ "$(SIGN_ID)" = "-" ]; then codesign --force --sign - --identifier com.boredjar.splix-macos.airprint $@; \
	else codesign --force --sign "$(SIGN_ID)" --options runtime --timestamp --identifier com.boredjar.splix-macos.airprint $@; fi

clean:
	rm -rf $(BUILD)

.PHONY: all clean
