CC      ?= gcc
CFLAGS  ?= -std=c11 -D_POSIX_C_SOURCE=200809L -O2 -Wall -Wextra -Wpedantic -Werror
CPPFLAGS = -Iinclude
TARGET   = ibasho-ctl
SRCS     = src/main.c src/util.c src/status.c src/doctor.c src/update.c src/profile.c
OBJS     = $(SRCS:.c=.o)
PREFIX  ?= /usr/local

.PHONY: all clean test install

all: $(TARGET)

$(TARGET): $(OBJS)
	$(CC) $(CFLAGS) -o $@ $(OBJS)

%.o: %.c include/ibasho_ctl.h
	$(CC) $(CFLAGS) $(CPPFLAGS) -c $< -o $@

test: $(TARGET)
	sh tests/run_tests.sh ./$(TARGET)

install: $(TARGET)
	install -Dm755 $(TARGET) $(DESTDIR)$(PREFIX)/bin/$(TARGET)

clean:
	rm -f $(OBJS) $(TARGET)
