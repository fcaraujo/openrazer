# SPDX-License-Identifier: GPL-2.0-or-later

"""
DPI change notifier for Razer devices.

Monitors DPI changes (including hardware button presses) and shows
desktop notifications via notify-send.
"""
import logging
import threading
import time
import subprocess


class DPINotifier(threading.Thread):
    """
    Thread to monitor and notify DPI changes
    """

    def __init__(self, parent, device_id, device_name):
        super().__init__()
        self._logger = logging.getLogger('razer.device{0}.dpinotifier'.format(device_id))

        self.event = threading.Event()
        self.frequency = 0.5  # Poll every 0.5 seconds for responsive DPI detection

        self._shutdown = False
        self._device_name = device_name

        # Store reference to parent's getDPI function
        self._get_dpi_func = parent.getDPI

        self._last_dpi = None

    @property
    def shutdown(self):
        """
        Get the shutdown flag
        """
        return self._shutdown

    @shutdown.setter
    def shutdown(self, value):
        """
        Set the shutdown flag

        :param value: Shutdown
        :type value: bool
        """
        self._shutdown = value

    def show_notification(self, dpi_x: int, dpi_y: int) -> None:
        """
        Show a desktop notification for DPI change

        :param dpi_x: DPI X value
        :param dpi_y: DPI Y value
        """
        try:
            if dpi_x == dpi_y:
                message = "DPI: {0}".format(dpi_x)
            else:
                message = "DPI: {0} x {1}".format(dpi_x, dpi_y)

            subprocess.run(["notify-send", "-a", "OpenRazer", "-i", "input-mouse", "-t", "2000", self._device_name, message],
                           check=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        except subprocess.CalledProcessError as e:
            self._logger.warning("Failed to show notification: {0}".format(e.output.strip() if e.output else str(e)))
        except FileNotFoundError:
            self._logger.debug("notify-send not available")

    def check_dpi(self):
        """
        Check current DPI and notify if changed
        """
        try:
            current_dpi = self._get_dpi_func()

            if self._last_dpi is not None and current_dpi != self._last_dpi:
                self._logger.debug("DPI changed: {0} -> {1}".format(self._last_dpi, current_dpi))
                self.show_notification(current_dpi[0], current_dpi[1])

            self._last_dpi = current_dpi

        except Exception as e:
            self._logger.debug("Error reading DPI: {0}".format(e))

    def run(self):
        """
        Main thread function
        """

        while not self._shutdown:
            if self.event.is_set() and self.frequency > 0:
                self.check_dpi()
                time.sleep(self.frequency)
            else:
                time.sleep(0.1)

        self._logger.debug("Shutting down DPI notifier")


class DPIManager(object):
    """
    Class which manages the overall process of notifying DPI changes
    """

    def __init__(self, parent, device_number, device_name):
        self._logger = logging.getLogger('razer.device{0}.dpimanager'.format(device_number))
        self._parent = parent

        self._dpi_thread = DPINotifier(parent, device_number, device_name)
        self._dpi_thread.start()

        self._is_closed = False

    def close(self):
        """
        Close the manager, stop DPI notifier thread
        """
        if not self._is_closed:
            self._logger.debug("Closing DPI Manager")
            self._is_closed = True

            self._dpi_thread.shutdown = True
            self._dpi_thread.join(timeout=2)
            if self._dpi_thread.is_alive():
                self._logger.error("Could not stop DPINotifier thread")

    def __del__(self):
        self.close()

    @property
    def active(self):
        return self._dpi_thread.event.is_set()

    @active.setter
    def active(self, value):
        if value:
            self._dpi_thread.event.set()
        else:
            self._dpi_thread.event.clear()

    @property
    def frequency(self):
        return self._dpi_thread.frequency

    @frequency.setter
    def frequency(self, frequency):
        self._dpi_thread.frequency = frequency
