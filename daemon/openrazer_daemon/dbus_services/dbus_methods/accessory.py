# SPDX-License-Identifier: GPL-2.0-or-later

"""
Module for accessory methods
"""
import struct

from openrazer_daemon.dbus_services import endpoint


@endpoint('razer.device.dpi', 'getDPI', out_sig='ai')
def get_dpi_xy(self):
    """
    Get the DPI of the mouse via dock

    :return: List of X, Y DPI
    :rtype: list of int
    """
    self.logger.debug("DBus call get_dpi_xy")

    driver_path = self.get_driver_path('mouse_dpi')

    with open(driver_path, 'rb') as driver_file:
        data = driver_file.read()
        # Driver returns 4 bytes: X_hi, X_lo, Y_hi, Y_lo (big-endian)
        dpi_x = struct.unpack('>H', data[0:2])[0]
        dpi_y = struct.unpack('>H', data[2:4])[0]
        return [dpi_x, dpi_y]


@endpoint('razer.device.dpi', 'setDPI', in_sig='qq')
def set_dpi_xy(self, dpi_x, dpi_y):
    """
    Set the DPI of the mouse via dock

    :param dpi_x: X DPI
    :type dpi_x: int
    :param dpi_y: Y DPI (ignored, uses dpi_x for both)
    :type dpi_y:int
    """
    self.logger.debug("DBus call set_dpi_xy")

    driver_path = self.get_driver_path('mouse_dpi')
    dpi_bytes = struct.pack('<H', dpi_x)

    with open(driver_path, 'wb') as driver_file:
        driver_file.write(dpi_bytes)


@endpoint('razer.device.misc.mug', 'isMugPresent', out_sig='b')
def is_mug_present(self):
    """
    Get if the mug is present
    """
    self.logger.debug("DBus call is_mug_present")

    driver_path = self.get_driver_path('is_mug_present')

    with open(driver_path, 'r') as driver_file:
        return int(driver_file.read().strip()) == 1
