package main

import "syscall"

func nearbyFD(fd uintptr) syscall.Handle { return syscall.Handle(fd) }
