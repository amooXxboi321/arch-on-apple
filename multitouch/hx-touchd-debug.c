// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * Copyright (C) 2020 Corellium LLC
 */

#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <stdarg.h>
#include <sys/fcntl.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <errno.h>
#include <unistd.h>
#include <time.h>
#include <sys/time.h>

#include "mtfw.h"
#include "syscfg.h"

struct hxt_metrics {
    int left, right;
    int top, bottom;
};

#define HXT_IOC_MAGIC           'h'
#define HXT_IOC_SET_CS          _IOW(HXT_IOC_MAGIC, 1, uint32_t)
#define HXT_IOC_RESET           _IO(HXT_IOC_MAGIC, 2)
#define HXT_IOC_READY           _IO(HXT_IOC_MAGIC, 3)
#define HXT_IOC_SETUP_IRQ       _IO(HXT_IOC_MAGIC, 4)
#define HXT_IOC_WAIT_IRQ        _IOW(HXT_IOC_MAGIC, 5, uint32_t)
#define HXT_IOC_METRICS         _IOW(HXT_IOC_MAGIC, 6, struct hxt_metrics)

#define MAX_DATA_CHUNK          16384

#define MT_CMD_LAST             0xE1
#define MT_DEV_INFO             0xE2
#define MT_REP_INFO             0xE3
#define MT_CTRL_WRITE_SHORT     0xE4
#define MT_CTRL_WRITE_LONG      0xE5
#define MT_CTRL_READ_SHORT      0xE6
#define MT_CTRL_READ_LONG       0xE7
#define MT_READ_FRAME_LEN       0xEA
#define MT_READ_LEN             0xEB
#define MT_SPI_Z2_WAKE_CMD      0xEE

static mtfw_item_t *mt_firmware;
static unsigned mt_type;
static char read_report_failure[256];

struct runtime_options {
    unsigned diagnostic;
    unsigned diagnostic_ms;
    unsigned wake_delay_us;
    unsigned post_wake_delay_us;
    unsigned report_retries;
    unsigned retry_delay_ms;
    unsigned firmware_irq_timeout_ms;
    unsigned extra_wake_count;
};

static struct runtime_options opts = {
    0,
    5000,
    1000,
    0,
    3,
    1000,
    500,
    0
};

static unsigned long long now_us(void)
{
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return (unsigned long long)tv.tv_sec * 1000000ull + tv.tv_usec;
}

static void tslog(const char *stage, const char *fmt, ...)
{
    va_list ap;
    fprintf(stderr, "[%llu.%06llu] %-18s ",
            now_us() / 1000000ull, now_us() % 1000000ull, stage);
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fprintf(stderr, "\n");
}

static const char *hxt_ioctl_name(unsigned long req)
{
    switch(req) {
    case HXT_IOC_SET_CS: return "HXT_IOC_SET_CS";
    case HXT_IOC_RESET: return "HXT_IOC_RESET";
    case HXT_IOC_READY: return "HXT_IOC_READY";
    case HXT_IOC_SETUP_IRQ: return "HXT_IOC_SETUP_IRQ";
    case HXT_IOC_WAIT_IRQ: return "HXT_IOC_WAIT_IRQ";
    case HXT_IOC_METRICS: return "HXT_IOC_METRICS";
    default: return "HXT_IOC_UNKNOWN";
    }
}

static const char *mtfw_item_name(unsigned type)
{
    switch(type) {
    case MTFW_WRITE: return "MTFW_WRITE";
    case MTFW_WRITE_ACK: return "MTFW_WRITE_ACK";
    case MTFW_WAIT_IRQ: return "MTFW_WAIT_IRQ";
    case MTFW_SET_TYPE: return "MTFW_SET_TYPE";
    default: return "MTFW_UNKNOWN";
    }
}

static void hex_dump_limited(const char *stage, const char *prefix, const unsigned char *buf, unsigned len)
{
    unsigned i, limit = len;
    fprintf(stderr, "[%llu.%06llu] %-18s %s len=%u",
            now_us() / 1000000ull, now_us() % 1000000ull, stage, prefix, len);
    for(i=0; i<limit; i++)
        fprintf(stderr, " %02x", buf[i]);
    fprintf(stderr, "\n");
}

static void log_controller_response(const char *stage, const unsigned char *buf, unsigned len)
{
    static unsigned repeated_4f81;
    int saw_4f81 = 0;

    if(!len)
        return;

    if(len >= 2) {
        tslog(stage, "parsed report-id candidates raw0=0x%02x raw1=0x%02x", buf[0], buf[1]);
        if(buf[0] == 0x4f && buf[1] == 0x81)
            saw_4f81 = 1;
        if(len >= 5) {
            tslog(stage, "parsed framed payload candidates payload0=0x%02x payload1=0x%02x status=0x%02x",
                  buf[3], buf[4], buf[2]);
            if(buf[3] == 0x4f && buf[4] == 0x81)
                saw_4f81 = 1;
        }
    } else {
        tslog(stage, "parsed report-id candidate byte0=0x%02x", buf[0]);
    }

    if(saw_4f81) {
        repeated_4f81++;
        tslog(stage, "repeated 4f 81 response count=%u", repeated_4f81);
    } else {
        repeated_4f81 = 0;
    }
}

static void log_report_payload_response(const char *stage, const unsigned char *buf, unsigned len)
{
    if(!len)
        return;

    if(len >= 2) {
        tslog(stage, "parsed report payload candidates payload0=0x%02x payload1=0x%02x", buf[0], buf[1]);
        if(buf[0] == 0x4f && buf[1] == 0x81)
            tslog(stage, "4f 81 report payload observed");
    } else {
        tslog(stage, "parsed report payload candidate payload0=0x%02x", buf[0]);
    }
}

static int hxt_ioctl(int fd, const char *stage, unsigned long req, unsigned long arg, int has_arg)
{
    int rc;
    if(has_arg)
        tslog(stage, "ioctl %s arg=%lu", hxt_ioctl_name(req), arg);
    else
        tslog(stage, "ioctl %s", hxt_ioctl_name(req));
    if(req == HXT_IOC_SET_CS)
        tslog(stage, "chip-select %s", arg ? "assert" : "deassert");
    rc = has_arg ? ioctl(fd, req, arg) : ioctl(fd, req);
    tslog(stage, "ioctl %s rc=%d errno=%d", hxt_ioctl_name(req), rc, rc < 0 ? errno : 0);
    return rc;
}

static ssize_t hxt_write(int fd, const void *buf, size_t len, const char *stage)
{
    ssize_t rc;
    hex_dump_limited(stage, "write", buf, len);
    rc = write(fd, buf, len);
    tslog(stage, "write rc=%zd expected=%zu errno=%d", rc, len, rc < 0 ? errno : 0);
    return rc;
}

static ssize_t hxt_read(int fd, void *buf, size_t len, const char *stage)
{
    ssize_t rc = read(fd, buf, len);
    tslog(stage, "read rc=%zd expected=%zu errno=%d", rc, len, rc < 0 ? errno : 0);
    if(rc > 0) {
        hex_dump_limited(stage, "read", buf, rc);
        log_controller_response(stage, buf, rc);
    }
    return rc;
}

static void log_mtfw_item(unsigned idx, mtfw_item_t *item)
{
    hex_dump_limited("mtfw-item", mtfw_item_name(item->type), item->data ? item->data : (unsigned char *)"", item->size);
    tslog("mtfw-item", "index=%u type=%s size=%u", idx, mtfw_item_name(item->type), item->size);
}

static void log_syscfg_provider_values(const char *syscfg)
{
    static const struct {
        const char *provider;
        const char *tag;
    } providers[] = {
        { "multi-touch-calibration", "MtCl" },
        { "orb-gap-cal", "OrbG" },
        { "orb-force-cal", "OFCl" },
        { "shape-dynamic-accel-cal", "SDAC" },
        { "prox-calibration", "PxCl" },
    };
    unsigned i;
    unsigned long len;
    unsigned char *value;
    for(i=0; i<sizeof(providers)/sizeof(providers[0]); i++) {
        len = 0;
        value = syscfg_get(syscfg, providers[i].tag, &len);
        if(value) {
            tslog("syscfg", "provider=%s tag=%s selected_by_syscfg_get length=%lu", providers[i].provider, providers[i].tag, len);
            hex_dump_limited("syscfg", providers[i].tag, value, len);
            free(value);
        } else {
            tslog("syscfg", "provider=%s tag=%s missing_or_malformed", providers[i].provider, providers[i].tag);
        }
    }
}

static void set_read_report_failure(const char *fmt, ...)
{
    va_list ap;

    va_start(ap, fmt);
    vsnprintf(read_report_failure, sizeof(read_report_failure), fmt, ap);
    va_end(ap);
}

static const char *get_read_report_failure(void)
{
    return read_report_failure[0] ? read_report_failure : "none";
}

static int parse_uint_option(const char *opt, const char *val, unsigned *out)
{
    char *end;
    unsigned long parsed;

    if(!val || !*val) {
        fprintf(stderr, "%s requires a value\n", opt);
        return 1;
    }

    errno = 0;
    parsed = strtoul(val, &end, 0);
    if(errno || *end || parsed > 0xfffffffful) {
        fprintf(stderr, "invalid value for %s: %s\n", opt, val);
        return 1;
    }

    *out = (unsigned)parsed;
    return 0;
}

static void usage(const char *argv0)
{
    fprintf(stderr,
            "usage: %s [options] <personality> <fwimage> <syscfg>\n"
            "       <personality> = C1F5D,2\n"
            "       <fwimage> = D10.mtprops\n"
            "       <syscfg> = /dev/block/nvme0n3\n"
            "   or: %s [options] <fwlist> <syscfg>\n"
            "       <fwlist> = file with <personality> <fwimage> pairs\n"
            "options:\n"
            "       --diagnostic                  boot, wake, scan D9, then exit\n"
            "       --diagnostic-ms N             diagnostic scan duration (default: 5000)\n"
            "       --post-wake-delay-us N        delay after wake sequence (default: 0)\n"
            "       --extra-wake-count N          extra wake packets after first wake (default: 0)\n"
            "       --report-retries N            normal-mode D9 retries after first attempt (default: 3)\n"
            "       --retry-delay-ms N            normal-mode delay between retries (default: 1000)\n"
            "       --firmware-irq-timeout-ms N   timeout for MTFW_WAIT_IRQ items (default: 500)\n",
            argv0, argv0);
}

static int bootload(int fd)
{
    unsigned i;
    size_t sz;
    ssize_t xfer;
    unsigned idx = 0;
    unsigned char buf[16], rdbuf[MAX_DATA_CHUNK];
    mtfw_item_t *iter;

    if(hxt_ioctl(fd, "boot-reset", HXT_IOC_RESET, 0, 0)) {
        perror("failed resetting controller");
        return 1;
    }

    memset(buf, 0, sizeof(buf));

    if(hxt_write(fd, buf, 4, "boot-probe") != 4) {
        perror("failed writing command");
        return 1;
    }
    if(hxt_read(fd, buf, 4, "boot-probe") != 4) {
        perror("failed reading result");
        return 1;
    }
    usleep(1000);

    if(hxt_ioctl(fd, "boot-irq", HXT_IOC_SETUP_IRQ, 0, 0)) {
        perror("failed enabling IRQ");
        return 1;
    }

    if(hxt_ioctl(fd, "boot-reset", HXT_IOC_RESET, 0, 0)) {
        perror("failed resetting controller");
        return 1;
    }

    if(hxt_ioctl(fd, "boot-irq", HXT_IOC_WAIT_IRQ, 500, 1))
        perror("failed waiting for boot IRQ");

    memset(buf, 0, sizeof(buf));

    if(hxt_ioctl(fd, "boot-sync", HXT_IOC_SET_CS, 1, 1)) {
        perror("failed asserting CS#");
        return 1;
    }
    usleep(1000);

    if(hxt_write(fd, buf, 4, "boot-sync") != 4) {
        perror("failed writing command");
        return 1;
    }
    if(hxt_read(fd, buf, 4, "boot-sync") != 4) {
        perror("failed reading result");
        return 1;
    }

    if(hxt_ioctl(fd, "boot-sync", HXT_IOC_SET_CS, 0, 1)) {
        perror("failed deasserting CS#");
        return 1;
    }

    for(iter=mt_firmware; iter; iter=iter->next, idx++) {
        log_mtfw_item(idx, iter);
        switch(iter->type) {
        case MTFW_SET_TYPE:
            mt_type = 0;
            memcpy(&mt_type, iter->data, iter->size);
            tslog("mtfw-item", "index=%u mt_type=%u", idx, mt_type);
            break;

        case MTFW_WRITE:
        case MTFW_WRITE_ACK:
            if(hxt_ioctl(fd, "mtfw-write", HXT_IOC_SET_CS, 1, 1)) {
                perror("failed asserting CS#");
                return 1;
            }
            usleep(1000);
            for(i=0; i<iter->size; i+=MAX_DATA_CHUNK) {
                sz = iter->size - i;
                if(sz > MAX_DATA_CHUNK)
                    sz = MAX_DATA_CHUNK;

                tslog("mtfw-write", "item=%u chunk_offset=%u chunk_size=%zu", idx, i, sz);
                xfer = hxt_write(fd, iter->data + i, sz, "mtfw-write");
                if(xfer < 0 || (size_t)xfer != sz) {
                    perror("failed writing data block");
                    return 1;
                }
                xfer = hxt_read(fd, rdbuf, sz, "mtfw-write");
                if(xfer < 0 || (size_t)xfer != sz) {
                    perror("failed reading result");
                    return 1;
                }
            }
            if(hxt_ioctl(fd, "mtfw-write", HXT_IOC_SET_CS, 0, 1)) {
                perror("failed deasserting CS#");
                return 1;
            }

            if(iter->type == MTFW_WRITE_ACK) {
                buf[0] = 0x1A;
                buf[1] = 0xA1;
                if(hxt_ioctl(fd, "mtfw-ack", HXT_IOC_SET_CS, 1, 1)) {
                    perror("failed asserting CS#");
                    return 1;
                }
                usleep(1000);
                if(hxt_write(fd, buf, 2, "mtfw-ack") != 2) {
                    perror("failed writing data block");
                    return 1;
                }
                if(hxt_read(fd, buf, 2, "mtfw-ack") != 2) {
                    perror("failed reading result");
                    return 1;
                }
                if(hxt_ioctl(fd, "mtfw-ack", HXT_IOC_SET_CS, 0, 1)) {
                    perror("failed deasserting CS#");
                    return 1;
                }
                usleep(1000);
            }

            break;

        case MTFW_WAIT_IRQ:
            tslog("mtfw-wait-irq", "item=%u waiting for firmware IRQ", idx);
            tslog("mtfw-wait-irq", "timeout_ms=%u", opts.firmware_irq_timeout_ms);
            if(hxt_ioctl(fd, "mtfw-wait-irq", HXT_IOC_WAIT_IRQ, opts.firmware_irq_timeout_ms, 1)) {
                tslog("mtfw-wait-irq", "ioctl HXT_IOC_WAIT_IRQ failed errno=%d", errno);
                perror("failed waiting for firmware IRQ");
                return 1;
            }
            tslog("mtfw-wait-irq", "ioctl HXT_IOC_WAIT_IRQ succeeded");
            break;
        }
    }

    usleep(50000);
    return 0;
}

static unsigned get16le(const unsigned char *buf)
{
    return ((unsigned)buf[1] << 8) | buf[0];
}

static void put16le(unsigned char *buf, unsigned val)
{
    buf[0] = val;
    buf[1] = val >> 8;
}

static int send_z2(int fd, unsigned char *cmd, unsigned char *rsp, const char *stage)
{
    unsigned char buf[16] = { 0 };
    unsigned i, csum = 0;

    if(!cmd)
        cmd = buf;
    if(!rsp)
        rsp = buf;

    for(i=0; i<14; i++)
        csum += cmd[i];
    put16le(cmd + 14, csum);
    tslog(stage, "z2 command=0x%02x report_id=0x%02x checksum=0x%04x", cmd[0], cmd[1], csum & 0xffff);

    if(hxt_ioctl(fd, stage, HXT_IOC_SET_CS, 1, 1)) {
        perror("failed asserting CS#");
        return 1;
    }
    usleep(1000);

    if(hxt_write(fd, cmd, 16, stage) != 16) {
        perror("failed writing command");
        return 1;
    }
    if(hxt_read(fd, rsp, 16, stage) != 16) {
        perror("failed reading result");
        return 1;
    }

    if(hxt_ioctl(fd, stage, HXT_IOC_SET_CS, 0, 1)) {
        perror("failed deasserting CS#");
        return 1;
    }
    usleep(1000);

    return 0;
}

static int send_wake(int fd)
{
    unsigned char cmd[16] = { MT_SPI_Z2_WAKE_CMD };;
    tslog("send-wake", "sending wake packet");
    return send_z2(fd, cmd, NULL, "send-wake");
}

static unsigned bytesum(const unsigned char *ptr, unsigned num)
{
    unsigned sum = 0;
    while(num --)
        sum += *(ptr ++);
    return sum;
}

static int read_report(int fd, unsigned char rpt, unsigned char *buf, unsigned *plen)
{
    unsigned char cmd[16] = { MT_REP_INFO, rpt };
    unsigned char rsp[16], *pbuf;
    unsigned len, rlen;
    read_report_failure[0] = 0;
    tslog("read-report", "request report=0x%02x max_len=%u", rpt, *plen);
    if(send_z2(fd, cmd, NULL, "read-report-info")) {
        set_read_report_failure("failed sending report-info request");
        tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
        return 1;
    }
    if(send_z2(fd, cmd, rsp, "read-report-info")) {
        set_read_report_failure("failed reading report-info response");
        tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
        return 1;
    }
    if(rsp[2]) {
        set_read_report_failure("controller status 0x%02x from report-info", rsp[2]);
        tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
        return 2;
    }
    len = get16le(rsp + 3);
    rlen = len < *plen ? len : *plen;
    *plen = len;
    tslog("read-report", "report=0x%02x controller_len=%u read_len=%u", rpt, len, rlen);
    if(rlen <= 11) {
        cmd[0] = MT_CTRL_READ_SHORT;
        if(send_z2(fd, cmd, NULL, "read-report-short")) {
            set_read_report_failure("failed sending short-read setup");
            tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
            return 1;
        }
        cmd[0] = MT_CMD_LAST;
        cmd[1] = 0;
        if(send_z2(fd, cmd, rsp, "read-report-short")) {
            set_read_report_failure("failed reading short report payload");
            tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
            return 1;
        }
        memcpy(buf, rsp + 3, rlen);
        hex_dump_limited("read-report", "payload", buf, rlen);
        log_report_payload_response("read-report", buf, rlen);
        return 0;
    }
    cmd[0] = MT_CTRL_READ_LONG;
    put16le(cmd + 3, rlen);
    if(send_z2(fd, cmd, NULL, "read-report-long")) {
        set_read_report_failure("failed sending long-read setup");
        tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
        return 1;
    }
    pbuf = malloc(rlen + 5);
    if(!pbuf) {
        set_read_report_failure("malloc failed size=%u", rlen + 5);
        tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
        return 1;
    }
    if(mt_type == 1) {
        memset(pbuf, 0, rlen + 5);
        pbuf[0] = MT_CTRL_READ_LONG;
        pbuf[1] = rpt;
        pbuf[2] = 1;
        put16le(pbuf + 3, rlen);
        put16le(pbuf + rlen + 3, bytesum(pbuf, rlen + 3));
    } else
        memset(pbuf, 0xA5, rlen + 5);
    if(hxt_ioctl(fd, "read-report-long", HXT_IOC_SET_CS, 1, 1)) {
        free(pbuf);
        perror("failed asserting CS#");
        set_read_report_failure("failed asserting CS for long report transfer errno=%d", errno);
        tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
        return 1;
    }
    usleep(1000);
    if(hxt_write(fd, pbuf, rlen + 5, "read-report-long") != rlen + 5) {
        free(pbuf);
        perror("failed writing command");
        set_read_report_failure("failed writing long report transfer");
        tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
        return 1;
    }
    if(hxt_read(fd, pbuf, rlen + 5, "read-report-long") != rlen + 5) {
        free(pbuf);
        perror("failed reading result");
        set_read_report_failure("failed reading long report payload");
        tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
        return 1;
    }
    if(hxt_ioctl(fd, "read-report-long", HXT_IOC_SET_CS, 0, 1)) {
        free(pbuf);
        perror("failed deasserting CS#");
        set_read_report_failure("failed deasserting CS after long report transfer errno=%d", errno);
        tslog("read-report", "failure report=0x%02x reason=%s", rpt, get_read_report_failure());
        return 1;
    }
    usleep(1000);
    memcpy(buf, pbuf + 3, rlen);
    hex_dump_limited("read-report", "payload", buf, rlen);
    log_report_payload_response("read-report", buf, rlen);
    free(pbuf);
    return 0;
}

static int write_report(int fd, unsigned char rpt, const unsigned char *buf, unsigned len)
{
    unsigned char cmd[16] = { MT_CTRL_WRITE_SHORT, rpt, len };
    memcpy(cmd + 3, buf, len);
    tslog("write-report", "report=0x%02x len=%u", rpt, len);
    hex_dump_limited("write-report", "payload", buf, len);
    if(send_z2(fd, cmd, NULL, "write-report"))
        return 1;
    cmd[0] = MT_CMD_LAST;
    cmd[1] = cmd[2] = 0;
    return send_z2(fd, cmd, NULL, "write-report");
}

static int valid_d9_report(const unsigned char *d9, unsigned len)
{
    if(len < 16) {
        tslog("d9-report", "invalid D9 reason=short report len=%u expected_at_least=16", len);
        return 0;
    }

    hex_dump_limited("d9-report", "valid-d9", d9, 16);
    tslog("d9-report", "metrics left=%d right=%d top=%d bottom=%d",
          (short)get16le(d9 + 8),
          (short)get16le(d9 + 12),
          (short)get16le(d9 + 14),
          (short)get16le(d9 + 10));
    return 1;
}

static void sleep_ms(unsigned ms)
{
    usleep((useconds_t)ms * 1000);
}

static int send_wake_sequence(int fd, int fatal)
{
    unsigned i;

    if(send_wake(fd)) {
        tslog("send-wake", "wake packet failed");
        if(fatal)
            return 1;
    }

    for(i=0; i<opts.extra_wake_count; i++) {
        tslog("send-wake", "sending extra wake %u of %u", i + 1, opts.extra_wake_count);
        if(send_wake(fd)) {
            tslog("send-wake", "extra wake %u failed", i + 1);
            if(fatal)
                return 1;
        }
    }

    if(opts.post_wake_delay_us) {
        tslog("post-wake", "delay_us=%u", opts.post_wake_delay_us);
        usleep(opts.post_wake_delay_us);
    }

    return 0;
}

static int run_diagnostic(int fd)
{
    unsigned char d9[16];
    unsigned len;
    unsigned attempts = 0;
    int res;
    unsigned long long end_us = now_us() + (unsigned long long)opts.diagnostic_ms * 1000ull;

    tslog("diagnostic", "start diagnostic_ms=%u", opts.diagnostic_ms);

    do {
        memset(d9, 0, sizeof(d9));
        len = sizeof(d9);
        attempts++;
        tslog("diagnostic", "D9 attempt=%u", attempts);
        res = read_report(fd, 0xD9, d9, &len);
        if(res == 0) {
            if(valid_d9_report(d9, len)) {
                tslog("diagnostic", "success valid D9 received attempts=%u", attempts);
                return 0;
            }
            tslog("diagnostic", "D9 attempt=%u failed reason=invalid D9 len=%u", attempts, len);
        } else {
            tslog("diagnostic", "D9 attempt=%u failed read_report_rc=%d reason=%s",
                  attempts, res, get_read_report_failure());
        }
    } while(now_us() < end_us);

    tslog("diagnostic", "failure no valid D9 received attempts=%u", attempts);
    fprintf(stderr, "touch controller did not come up correctly\n");
    return 1;
}

#if 0
static int dump_report(int fd, unsigned char rpt, unsigned maxl)
{
    unsigned char *pbuf = malloc(maxl);
    unsigned len = maxl, i;
    int res;
    if(!pbuf)
        return 1;
    res = read_report(fd, rpt, pbuf, &len);
    if(res == 0) {
        fprintf(stderr, "rpt %02x:", rpt);
        for(i=0; i<len && i<maxl; i++)
            fprintf(stderr, " %02x", pbuf[i]);
        fprintf(stderr, " [%d]\n", len);
    } else if(res == 2)
        fprintf(stderr, "rpt %02x: unsupported\n", rpt);
    free(pbuf);
    return res;
}
#endif

int main(int argc, char *argv[])
{
    int fd;
    int argi = 1;
    int posargc;
    char **posargv;
    const char *syscfg_path;
    unsigned char d9[16];
    struct hxt_metrics hxtm;
    unsigned len;
    unsigned retries;
    int report_res;
    FILE *flist;
    char llist[256], *sep;
    struct stat statbuf;

    while(argi < argc && !strncmp(argv[argi], "--", 2)) {
        if(!strcmp(argv[argi], "--diagnostic")) {
            opts.diagnostic = 1;
            argi++;
        } else if(!strcmp(argv[argi], "--diagnostic-ms")) {
            if(argi + 1 >= argc || parse_uint_option(argv[argi], argv[argi + 1], &opts.diagnostic_ms))
                return 1;
            argi += 2;
        } else if(!strcmp(argv[argi], "--post-wake-delay-us")) {
            if(argi + 1 >= argc || parse_uint_option(argv[argi], argv[argi + 1], &opts.post_wake_delay_us))
                return 1;
            argi += 2;
        } else if(!strcmp(argv[argi], "--extra-wake-count")) {
            if(argi + 1 >= argc || parse_uint_option(argv[argi], argv[argi + 1], &opts.extra_wake_count))
                return 1;
            argi += 2;
        } else if(!strcmp(argv[argi], "--report-retries")) {
            if(argi + 1 >= argc || parse_uint_option(argv[argi], argv[argi + 1], &opts.report_retries))
                return 1;
            argi += 2;
        } else if(!strcmp(argv[argi], "--retry-delay-ms")) {
            if(argi + 1 >= argc || parse_uint_option(argv[argi], argv[argi + 1], &opts.retry_delay_ms))
                return 1;
            argi += 2;
        } else if(!strcmp(argv[argi], "--firmware-irq-timeout-ms")) {
            if(argi + 1 >= argc || parse_uint_option(argv[argi], argv[argi + 1], &opts.firmware_irq_timeout_ms))
                return 1;
            argi += 2;
        } else if(!strcmp(argv[argi], "--help")) {
            usage(argv[0]);
            return 0;
        } else {
            fprintf(stderr, "unknown option: %s\n", argv[argi]);
            usage(argv[0]);
            return 1;
        }
    }

    posargc = argc - argi;
    posargv = argv + argi;

    if(posargc != 2 && posargc != 3) {
        usage(argv[0]);
        return 1;
    }

    retries = opts.report_retries;

    if(posargc == 3) {
        syscfg_path = posargv[2];
        mt_firmware = mtfw_load_firmware(posargv[0], posargv[1], posargv[2]);
    } else {
        syscfg_path = posargv[1];
        flist = fopen(posargv[0], "r");
        if(!flist) {
            fprintf(stderr, "failed opening firmware list\n");
            return 1;
        }
        while(fgets(llist, sizeof(llist), flist)) {
            sep = strpbrk(llist, "#\n\r");
            if(sep)
                *sep = 0;
            sep = strpbrk(llist, " \t");
            if(!sep)
                continue;
            *sep = 0;
            sep ++;
            while(*sep == ' ' || *sep == '\t')
                sep ++;

            if(stat(sep, &statbuf))
                continue;
            mt_firmware = mtfw_load_firmware(llist, sep, posargv[1]);
            if(mt_firmware)
                break;
        }
        fclose(flist);
    }
    if(!mt_firmware) {
        fprintf(stderr, "failed loading firmware\n");
        return 1;
    }
    log_syscfg_provider_values(syscfg_path);

retry:
    fd = open("/dev/hx-touch", O_RDWR);
    if(fd < 0) {
        perror("failed opening /dev/hx-touch");
        return 1;
    }

    if(bootload(fd))
        return 1;

    if(send_wake_sequence(fd, opts.diagnostic))
        return 1;

    if(opts.diagnostic) {
        report_res = run_diagnostic(fd);
        close(fd);
        return report_res;
    }

    len = 16;
    report_res = read_report(fd, 0xD9, d9, &len);
    if(report_res) {
        tslog("main", "D9 read failed rc=%d retries_remaining=%u", report_res, retries);
        if(!retries) {
            fprintf(stderr, "touch controller did not come up correctly\n");
            return 1;
        }
        retries --;
        close(fd);
        sleep_ms(opts.retry_delay_ms);
        goto retry;
    }
    if(len < 16)
        tslog("main", "D9 read returned short len=%u; continuing to preserve original behavior", len);

    hxtm.left = (short)get16le(d9 + 8);
    hxtm.right = (short)get16le(d9 + 12);
    hxtm.top = (short)get16le(d9 + 14);
    hxtm.bottom = (short)get16le(d9 + 10);
    hxt_ioctl(fd, "metrics", HXT_IOC_METRICS, (unsigned long)&hxtm, 1);

    switch(mt_type) {
    case 1:
        write_report(fd, 0x9D, (unsigned char *)"\x01\x00\x00\x00\x00\x00\x00\x00", 8);
        write_report(fd, 0xBF, (unsigned char *)"\x9D\x81\x09\x00", 4);
        write_report(fd, 0xAF, (unsigned char *)"\x00", 1);
        break;
    case 2:
        write_report(fd, 0xAF, (unsigned char *)"\x00", 1);
        break;
    }

    hxt_ioctl(fd, "ready", HXT_IOC_READY, 0, 0);

    while(1)
        sleep(60);

    close(fd);

    return 0;
}
