CC      ?= gcc
CFLAGS  ?= -std=c11 -D_POSIX_C_SOURCE=200809L -O2 -Wall -Wextra -Wpedantic -Werror
CPPFLAGS = -Iinclude
TARGET   = ibasho-hw
SRCS     = src/main.c src/probe.c src/pci_db.c src/planner.c
OBJS     = $(SRCS:.c=.o)
PREFIX  ?= /usr/local

.PHONY: all clean test install

all: $(TARGET)

$(TARGET): $(OBJS)
	$(CC) $(CFLAGS) -o $@ $(OBJS)

%.o: %.c include/ibasho_hw.h
	$(CC) $(CFLAGS) $(CPPFLAGS) -c $< -o $@

test: $(TARGET)
	sh tests/run_tests.sh ./$(TARGET)

install: $(TARGET)
	install -Dm755 $(TARGET) $(DESTDIR)$(PREFIX)/bin/$(TARGET)

clean:
	rm -f $(OBJS) $(TARGET)
