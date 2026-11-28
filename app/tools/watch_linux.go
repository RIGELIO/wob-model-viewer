// Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
package main

import (
	"errors"
	"os"
	"strconv"
	"strings"
)

type watchedProcess struct {
	process *os.Process
	start   string
}

func processStartTime(pid int) (string, error) {
	stat, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/stat")
	if err != nil {
		return "", err
	}
	// The executable name in parentheses can contain spaces and parentheses.
	text := string(stat)
	suffix := strings.LastIndexByte(text, ')')
	if suffix < 0 {
		return "", errors.New("malformed process stat")
	}
	fields := strings.Fields(text[suffix+1:])
	if len(fields) <= 19 {
		return "", errors.New("incomplete process stat")
	}
	if fields[0] == "Z" || fields[0] == "X" {
		return "", os.ErrProcessDone
	}
	return fields[19], nil
}

func openWatchedProcess(pid int) (*watchedProcess, error) {
	start, err := processStartTime(pid)
	if errors.Is(err, os.ErrNotExist) {
		return nil, os.ErrProcessDone
	}
	if err != nil {
		return nil, err
	}
	handle, err := os.FindProcess(pid)
	if err != nil {
		return nil, err
	}
	return &watchedProcess{handle, start}, nil
}

func (process *watchedProcess) alive() bool {
	start, err := processStartTime(process.process.Pid)
	return err == nil && start == process.start
}

func (process *watchedProcess) stop() error {
	if !process.alive() {
		return os.ErrProcessDone
	}
	return process.process.Kill()
}

func (process *watchedProcess) close() {
	_ = process.process.Release()
}
