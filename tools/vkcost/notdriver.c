/* SPDX-License-Identifier: GPL-3.0-or-later
 * notdriver.c - a shared library that is no Vulkan driver, for the test vkcost_driver (vkcost --driver) */
int vkcost_not_a_driver(void);
int vkcost_not_a_driver(void)
{
    return 0;
}
