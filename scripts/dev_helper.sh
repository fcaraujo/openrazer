#!/bin/bash
# Development helper script for Mouse Dock Pro implementation
# Cross-platform (Linux/macOS) and idempotent

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
CONFIG_DIR="/tmp/openrazer_dev_config"
TEST_DIR="/tmp/openrazer_dev_test"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

info() { echo -e "${GREEN}[INFO]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

usage() {
    cat << EOF
Usage: $0 <command>

Commands:
  check-deps      Check development dependencies
  setup-dirs      Create temporary directories for testing
  clean-dirs      Remove temporary directories
  run-daemon      Run daemon in foreground with verbose logging
  run-fake        Run daemon with fake devices
  build-driver    Build kernel driver (Linux only)
  format          Format source code
  generate        Generate fake drivers and appstream
  list-devices    List connected Razer devices
  check-sysfs     Check sysfs attributes for Razer devices
  usb-tree        Show USB device tree for Razer devices
  help            Show this help message

EOF
}

check_deps() {
    info "Checking dependencies..."

    local missing=()

    # Python dependencies
    python3 -c "import dbus" 2>/dev/null || missing+=("python3-dbus")
    python3 -c "import gi" 2>/dev/null || missing+=("python3-gi")
    python3 -c "import numpy" 2>/dev/null || missing+=("python3-numpy")
    python3 -c "import pyudev" 2>/dev/null || missing+=("python3-pyudev")
    python3 -c "import setproctitle" 2>/dev/null || missing+=("python3-setproctitle")
    python3 -c "import daemonize" 2>/dev/null || missing+=("python3-daemonize")

    # Build tools (Linux only)
    if [[ "$OSTYPE" == "linux-gnu"* ]]; then
        command -v make >/dev/null || missing+=("make")
        command -v gcc >/dev/null || missing+=("gcc")
    fi

    if [ ${#missing[@]} -eq 0 ]; then
        info "All dependencies satisfied!"
    else
        warn "Missing dependencies: ${missing[*]}"
        echo ""
        echo "Install on Fedora/Bazzite:"
        echo "  sudo dnf install ${missing[*]}"
        echo ""
        echo "Install on Debian/Ubuntu:"
        echo "  sudo apt install ${missing[*]}"
    fi
}

setup_dirs() {
    info "Setting up temporary directories..."

    mkdir -p "$CONFIG_DIR"/{data,logs}
    mkdir -p "$TEST_DIR"

    info "Config dir: $CONFIG_DIR"
    info "Test dir: $TEST_DIR"
}

clean_dirs() {
    info "Cleaning temporary directories..."

    rm -rf "$CONFIG_DIR" "$TEST_DIR"

    info "Done"
}

run_daemon() {
    info "Starting daemon in foreground..."

    setup_dirs

    cd "$PROJECT_ROOT"
    PYTHONPATH="pylib:daemon" python3 ./daemon/run_openrazer_daemon.py \
        -Fv \
        --config="$PROJECT_ROOT/daemon/resources/razer.conf" \
        --run-dir="$CONFIG_DIR/data" \
        --log-dir="$CONFIG_DIR/logs"
}

run_fake() {
    info "Starting daemon with fake devices..."

    setup_dirs

    cd "$PROJECT_ROOT"

    # Create fake device interactively or use provided device
    local device="${1:-}"

    if [ -z "$device" ]; then
        if command -v zenity >/dev/null 2>&1; then
            "$SCRIPT_DIR/setup_fake_devices.sh"
            return
        else
            warn "zenity not found. Specify device name:"
            echo "  $0 run-fake razermousedock"
            echo "  $0 run-fake razerbasiliskv3prowired"
            echo ""
            echo "Available devices:"
            ls "$PROJECT_ROOT/pylib/openrazer/_fake_driver/"*.cfg | xargs -n1 basename | sed 's/.cfg$//'
            return 1
        fi
    fi

    # Create fake device
    "$SCRIPT_DIR/create_fake_device.py" --dest "$TEST_DIR" "$device" &
    local fake_pid=$!

    # Give it time to start
    sleep 1

    # Start daemon
    PYTHONPATH="pylib:daemon" python3 ./daemon/run_openrazer_daemon.py \
        -Fv \
        --config="$PROJECT_ROOT/daemon/resources/razer.conf" \
        --run-dir="$CONFIG_DIR/data" \
        --log-dir="$CONFIG_DIR/logs" \
        --test-dir="$TEST_DIR"

    # Cleanup
    kill $fake_pid 2>/dev/null || true
}

build_driver() {
    if [[ "$OSTYPE" != "linux-gnu"* ]]; then
        error "Driver build only supported on Linux"
        return 1
    fi

    info "Building kernel driver..."

    cd "$PROJECT_ROOT"
    make driver

    info "Built drivers:"
    ls -la driver/*.ko 2>/dev/null || warn "No .ko files found"
}

format_source() {
    info "Formatting source code..."

    cd "$PROJECT_ROOT"
    ./scripts/format_source.sh

    info "Done"
}

generate_files() {
    info "Generating fake drivers and appstream..."

    cd "$PROJECT_ROOT"

    info "Generating fake drivers..."
    ./scripts/generate_all_fake_drivers.sh -f

    info "Generating appstream metadata..."
    ./scripts/generate_appstream_file.sh

    info "Done"
}

list_devices() {
    info "Connected Razer devices:"
    echo ""

    if command -v lsusb >/dev/null 2>&1; then
        lsusb | grep -i "1532" || warn "No Razer devices found"
    else
        warn "lsusb not available"
    fi

    echo ""
    info "Device details:"

    # Mouse Dock Pro
    lsusb -d 1532:00a4 2>/dev/null && echo "  ^ Mouse Dock Pro" || true

    # Mouse Dock (original)
    lsusb -d 1532:007e 2>/dev/null && echo "  ^ Mouse Dock" || true

    # Basilisk V3 Pro
    lsusb -d 1532:00aa 2>/dev/null && echo "  ^ Basilisk V3 Pro (Wired)" || true
    lsusb -d 1532:00ab 2>/dev/null && echo "  ^ Basilisk V3 Pro (Wireless)" || true
}

check_sysfs() {
    if [[ "$OSTYPE" != "linux-gnu"* ]]; then
        error "sysfs check only available on Linux"
        return 1
    fi

    info "Checking sysfs for Razer devices..."
    echo ""

    for driver in razeraccessory razermouse razerkbd razerkraken; do
        local path="/sys/bus/hid/drivers/$driver"
        if [ -d "$path" ]; then
            info "Driver: $driver"
            for device in "$path"/0003:1532:*; do
                if [ -d "$device" ]; then
                    echo "  Device: $(basename "$device")"
                    if [ -f "$device/device_type" ]; then
                        echo "    Type: $(cat "$device/device_type")"
                    fi
                fi
            done
        fi
    done
}

usb_tree() {
    info "USB tree for Razer devices..."

    if command -v lsusb >/dev/null 2>&1; then
        lsusb -t 2>/dev/null | grep -A2 -B2 "1532" || \
            lsusb | grep "1532" || \
            warn "No Razer devices found"
    else
        warn "lsusb not available"
    fi
}

# Main
case "${1:-help}" in
    check-deps)
        check_deps
        ;;
    setup-dirs)
        setup_dirs
        ;;
    clean-dirs)
        clean_dirs
        ;;
    run-daemon)
        run_daemon
        ;;
    run-fake)
        run_fake "$2"
        ;;
    build-driver)
        build_driver
        ;;
    format)
        format_source
        ;;
    generate)
        generate_files
        ;;
    list-devices)
        list_devices
        ;;
    check-sysfs)
        check_sysfs
        ;;
    usb-tree)
        usb_tree
        ;;
    help|--help|-h)
        usage
        ;;
    *)
        error "Unknown command: $1"
        usage
        exit 1
        ;;
esac
