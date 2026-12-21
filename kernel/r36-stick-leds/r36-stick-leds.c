// SPDX-License-Identifier: GPL-2.0-only
/*
 * R36 Ultra stick lights ("keros,lite" chip in the stock device tree).
 *
 * The chip has nine fixed effects, chosen by counting pulses on one GPIO:
 * 6 ms high, 1 ms low, then N x (1 ms high + 1 ms low), then 5 ms low.
 * N = 1..9 is an effect, 11 is off. Protocol documented by Imanol-Mikel Barba
 * Sabariego (github.com/ImanolBarba/keros-leds); this is a separate driver.
 *
 * /sys/class/leds/r36:sticks/brightness: 0 off, 1 red, 2 yellow, 3 green,
 * 4 cyan, 5 blue, 6 magenta, 7 white, 8 pulse, 9 rainbow
 */
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/irqflags.h>
#include <linux/leds.h>
#include <linux/mod_devicetable.h>
#include <linux/module.h>
#include <linux/platform_device.h>

#define EFFECT_MAX	9
#define EFFECT_OFF	11

struct stick_leds {
	struct led_classdev cdev;
	struct gpio_desc *ctrl;
};

static int stick_leds_set(struct led_classdev *cdev, enum led_brightness effect)
{
	struct stick_leds *leds = container_of(cdev, struct stick_leds, cdev);
	unsigned int pulses = effect ? effect : EFFECT_OFF;
	unsigned long flags;

	/* the chip rejects stretched pulses, so nothing may interrupt them (30 ms at most) */
	local_irq_save(flags);
	gpiod_set_value(leds->ctrl, 1);
	mdelay(6);
	gpiod_set_value(leds->ctrl, 0);
	mdelay(1);
	while (pulses--) {
		gpiod_set_value(leds->ctrl, 1);
		mdelay(1);
		gpiod_set_value(leds->ctrl, 0);
		mdelay(1);
	}
	local_irq_restore(flags);
	usleep_range(5000, 6000);
	return 0;
}

/* shortcut: no suspend/resume, add it if suspend is ever enabled on this system */
static int stick_leds_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct gpio_desc *enable;
	struct stick_leds *leds;

	leds = devm_kzalloc(dev, sizeof(*leds), GFP_KERNEL);
	if (!leds)
		return -ENOMEM;

	leds->ctrl = devm_gpiod_get(dev, "ctrl", GPIOD_OUT_LOW);
	if (IS_ERR(leds->ctrl))
		return dev_err_probe(dev, PTR_ERR(leds->ctrl), "no ctrl GPIO\n");
	enable = devm_gpiod_get(dev, "enable", GPIOD_OUT_HIGH);
	if (IS_ERR(enable))
		return dev_err_probe(dev, PTR_ERR(enable), "no enable GPIO\n");

	msleep(100);		/* chip start-up; the first command must be "off" */
	stick_leds_set(&leds->cdev, LED_OFF);

	leds->cdev.name = "r36:sticks";
	leds->cdev.max_brightness = EFFECT_MAX;
	leds->cdev.brightness_set_blocking = stick_leds_set;
	return devm_led_classdev_register(dev, &leds->cdev);
}

static const struct of_device_id stick_leds_of_match[] = {
	{ .compatible = "r36,stick-leds" },
	{ }
};
MODULE_DEVICE_TABLE(of, stick_leds_of_match);

static struct platform_driver stick_leds_driver = {
	.probe = stick_leds_probe,
	.driver = {
		.name = "r36-stick-leds",
		.of_match_table = stick_leds_of_match,
	},
};
module_platform_driver(stick_leds_driver);

MODULE_DESCRIPTION("R36 Ultra stick lights");
MODULE_LICENSE("GPL");
