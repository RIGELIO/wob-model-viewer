// Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
package main

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"time"
)

const healthPoll = time.Second
const logLimit = 1024 * 1024

func runWatchdog(args []string) error {
	if len(args) != 5 {
		return errors.New("usage: wob-gif watch PID run-directory engine-log viewer-executable timeout-seconds")
	}
	pid, err := strconv.Atoi(args[0])
	if err != nil || pid <= 1 || pid == os.Getpid() {
		return errors.New("invalid viewer process ID")
	}
	timeout, err := strconv.Atoi(args[4])
	if err != nil || timeout < 1 || timeout > 3600 {
		return errors.New("invalid watchdog timeout")
	}
	runDir, logPath, viewer := args[1], args[2], args[3]
	heartbeatPath := filepath.Join(runDir, "heartbeat")
	beat, err := os.Stat(heartbeatPath)
	if err != nil {
		return err
	}
	target, err := openWatchedProcess(pid)
	if err != nil {
		if cleanExit(runDir) {
			removeCleanRun(runDir)
			return nil
		}
		if errors.Is(err, os.ErrProcessDone) {
			return reportFailure(runDir, logPath, viewer, "unexpected_exit", time.Duration(timeout)*time.Second)
		}
		return err
	}
	defer target.close()
	if reason := monitorViewer(target, runDir, beat.ModTime(), time.Duration(timeout)*time.Second); reason != "" {
		return reportFailure(runDir, logPath, viewer, reason, time.Duration(timeout)*time.Second)
	}
	removeCleanRun(runDir)
	return nil
}

func monitorViewer(target *watchedProcess, runDir string, previousBeat time.Time, timeout time.Duration) string {
	heartbeatPath := filepath.Join(runDir, "heartbeat")
	ticker := time.NewTicker(healthPoll)
	defer ticker.Stop()
	lastPulse, lastPoll := time.Now(), time.Now()
	for now := range ticker.C {
		if cleanExit(runDir) {
			return ""
		}
		if !target.alive() {
			if cleanExit(runDir) {
				return ""
			}
			return "unexpected_exit"
		}
		beat, err := os.Stat(heartbeatPath)
		if err != nil {
			// Leave the viewer alone if the heartbeat directory is unavailable.
			lastPulse = now
		} else if !beat.ModTime().Equal(previousBeat) || now.Sub(lastPoll) > 5*healthPoll {
			previousBeat = beat.ModTime()
			lastPulse = now
		}
		lastPoll = now
		if now.Sub(lastPulse) < timeout || cleanExit(runDir) {
			continue
		}
		if err := target.stop(); err != nil {
			fmt.Fprintln(os.Stderr, "Could not stop frozen Viewer:", err)
			lastPulse = now
			continue
		}
		for tries := 0; tries < 30 && target.alive(); tries++ {
			time.Sleep(100 * time.Millisecond)
		}
		return "unresponsive"
	}
	return ""
}

func cleanExit(runDir string) bool {
	_, err := os.Stat(filepath.Join(runDir, "clean-exit"))
	return err == nil
}

func removeCleanRun(runDir string) {
	for _, name := range []string{"heartbeat", "clean-exit"} {
		_ = os.Remove(filepath.Join(runDir, name))
	}
	_ = os.Remove(runDir)
}

func reportFailure(runDir, logPath, viewer, reason string, timeout time.Duration) error {
	reportPath := filepath.Join(runDir, "crash.txt")
	file, err := os.OpenFile(reportPath, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return err
	}
	out := bufio.NewWriter(file)
	fmt.Fprintf(out, "WoB Model Viewer\nreason=%s\ntime=%s\ntimeout_seconds=%d\n\n--- Engine log (last 1 MiB) ---\n",
		reason, time.Now().UTC().Format(time.RFC3339), int(timeout.Seconds()))
	if log, err := os.Open(logPath); err == nil {
		if size, err := log.Stat(); err == nil {
			_, _ = log.Seek(max(0, size.Size()-logLimit), io.SeekStart)
			_, _ = io.CopyN(out, log, logLimit)
		}
		_ = log.Close()
	}
	err = errors.Join(out.Flush(), file.Close())
	if err != nil {
		return err
	}
	command := exec.Command(viewer, "--rendering-method", "gl_compatibility",
		"--windowed", "--resolution", "740x460", "--log-file", filepath.Join(runDir, "reporter.log"),
		"--", "--crash-report="+reportPath)
	if err = command.Start(); err != nil {
		return err
	}
	return command.Process.Release()
}
