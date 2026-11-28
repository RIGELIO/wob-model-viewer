// Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
package main

import (
	"os"
	"syscall"
)

type watchedProcess struct {
	handle syscall.Handle
}

func openWatchedProcess(pid int) (*watchedProcess, error) {
	const access = syscall.SYNCHRONIZE | syscall.PROCESS_TERMINATE
	const invalidParameter = syscall.Errno(87)
	handle, err := syscall.OpenProcess(access, false, uint32(pid))
	if err == invalidParameter {
		return nil, os.ErrProcessDone
	}
	if err != nil {
		return nil, err
	}
	return &watchedProcess{handle}, nil
}

func (process *watchedProcess) alive() bool {
	state, err := syscall.WaitForSingleObject(process.handle, 0)
	return err == nil && state == syscall.WAIT_TIMEOUT
}

func (process *watchedProcess) stop() error {
	if !process.alive() {
		return os.ErrProcessDone
	}
	return syscall.TerminateProcess(process.handle, 124)
}

func (process *watchedProcess) close() {
	_ = syscall.CloseHandle(process.handle)
}
