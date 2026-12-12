/* In-process adapter for selected handlers from the pinned ipmitool reference. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ipmitool/ipmi_chassis.h>
#include <ipmitool/ipmi_fru.h>
#include <ipmitool/ipmi_intf.h>
#include <ipmitool/ipmi_sdr.h>
#include <ipmitool/ipmi_sel.h>
#include <ipmitool/ipmi_sensor.h>

struct blob { const uint8_t *data; size_t size; };
struct snapshot {
    struct blob reading, fru;
    uint8_t fru_completion, fru_word_access, fru_read_limit;
};
struct fixture_reading { uint8_t number, completion; struct blob response; };
#include "replacement_data.h"

int verbose, csv_output;
static const struct snapshot *snapshot;
static unsigned sensor_reads, fru_info_reads, chassis_status_reads;
static unsigned fru_size_rejections;
static int exporting_fru, printing_fru, exporting_sdr, repository_only, listing_sensors;
static size_t exported_bytes;
static size_t exported_records;

static void require(int condition) {
    if (!condition) {
        fputs("unexpected request for the replacement fixture\n", stderr);
        exit(2);
    }
}

static int deny_interface_open(struct ipmi_intf *intf) {
    (void)intf;
    fputs("in-memory reference adapter attempted to open an interface\n", stderr);
    exit(2);
}

static struct ipmi_rs *deny_interface_exchange(struct ipmi_intf *intf, struct ipmi_rq *request) {
    (void)intf;
    (void)request;
    fputs("offline SEL adapter attempted a request\n", stderr);
    exit(2);
}

static struct ipmi_rs *respond_chassis_status(struct ipmi_intf *intf, struct ipmi_rq *request) {
    static struct ipmi_rs reply;
    (void)intf;
    require(chassis_status_reads == 0 && request->msg.netfn == IPMI_NETFN_CHASSIS &&
            request->msg.cmd == 1 && request->msg.lun == 0 && request->msg.data_len == 0);
    require(saved_chassis_status.size == 3 || saved_chassis_status.size == 4);
    ++chassis_status_reads;
    memcpy(reply.data, saved_chassis_status.data, saved_chassis_status.size);
    reply.data_len = saved_chassis_status.size;
    return &reply;
}

static struct ipmi_rs *respond_sel(struct ipmi_intf *intf, struct ipmi_rq *request) {
    static struct ipmi_rs reply;
    static size_t position;
    const size_t entries = saved_sel.size / 16;
    (void)intf;
    require(saved_sel.size % 16 == 0 && entries <= 256 &&
            request->msg.netfn == IPMI_NETFN_STORAGE && request->msg.lun == 0);
    memset(&reply, 0, sizeof(reply));
    if (request->msg.cmd == IPMI_CMD_GET_SEL_INFO) {
        require(request->msg.data_len == 0);
        reply.data[0] = 0x51;
        reply.data[1] = entries & 0xff;
        reply.data[2] = entries >> 8;
        reply.data_len = 14;
        return &reply;
    }
    require(request->msg.cmd == IPMI_CMD_GET_SEL_ENTRY &&
            request->msg.data_len == 6 && position < entries);
    const uint8_t *data = request->msg.data;
    const uint8_t *record = saved_sel.data + position * 16;
    require(data[0] == 0 && data[1] == 0 && data[4] == 0 && data[5] == 0xff);
    require(data[2] == (position ? record[0] : 0) &&
            data[3] == (position ? record[1] : 0));
    ++position;
    if (position == entries) {
        reply.data[0] = reply.data[1] = 0xff;
    } else {
        memcpy(reply.data, record + 16, 2);
    }
    memcpy(reply.data + 2, record, 16);
    reply.data_len = 18;
    return &reply;
}

static struct ipmi_rs *respond(struct ipmi_intf *intf, struct ipmi_rq *request) {
    static struct ipmi_rs reply;
    const uint8_t *data = request->msg.data;
    int length = request->msg.data_len;
    require(intf->target_addr == 0x20 && intf->target_channel == 0 &&
            intf->target_lun == 0 && request->msg.lun == 0);
    if (exporting_fru || printing_fru)
        require(request->msg.netfn == 0x0a &&
                (request->msg.cmd == 0x10 || request->msg.cmd == 0x11));
    if (exporting_sdr || repository_only || listing_sensors) {
        unsigned command = request->msg.netfn << 8 | request->msg.cmd;
        require(command == 0x0601 || command == 0x0a20 ||
                command == 0x0a22 || command == 0x0a23 ||
                (listing_sensors && command == 0x042d));
    }
    memset(&reply, 0, sizeof(reply));
    switch (request->msg.netfn << 8 | request->msg.cmd) {
    case 0x0601:
        require(length == 0);
        memcpy(reply.data, device_id.data, device_id.size);
        reply.data_len = device_id.size;
        break;
    case 0x0a20:
        require(length == 0);
        memcpy(reply.data, repo_info.data, repo_info.size);
        reply.data_len = repo_info.size;
        break;
    case 0x0a22:
        require(length == 0);
        reply.data[0] = 1;
        reply.data_len = 2;
        break;
    case 0x0a23: {
        require(length == 6 && data[0] == 1 && data[1] == 0);
        unsigned selector = data[2] | ((unsigned)data[3] << 8);
        size_t count = sizeof(records) / sizeof(records[0]);
        size_t index = selector == 0 ? 0 : selector - 1;
        require(index < count);
        struct blob record = records[index];
        require(data[4] + data[5] <= record.size);
        if (exporting_sdr && data[4] + data[5] == record.size) {
            require(index == exported_records);
            ++exported_records;
        }
        if (index + 1 == count) {
            reply.data[0] = reply.data[1] = 0xff;
        } else {
            memcpy(reply.data, records[index + 1].data, 2);
        }
        memcpy(reply.data + 2, record.data + data[4], data[5]);
        reply.data_len = 2 + data[5];
        break;
    }
    case 0x042d: {
        require(length == 1);
        struct blob reading = snapshot->reading;
        if (listing_sensors) {
            require(sensor_reads < sizeof(sensor_list_readings) / sizeof(sensor_list_readings[0]));
            const struct fixture_reading *next = &sensor_list_readings[sensor_reads];
            require(data[0] == next->number);
            reply.ccode = next->completion;
            reading = next->response;
        } else {
            require(data[0] == 0x31);
        }
        require(reading.size <= sizeof(reply.data));
        ++sensor_reads;
        memcpy(reply.data, reading.data, reading.size);
        reply.data_len = reading.size;
        break;
    }
    case 0x0a10:
        require(length == 1 && data[0] == 10);
        ++fru_info_reads;
        reply.ccode = snapshot->fru_completion;
        if (reply.ccode == 0) {
            reply.data[0] = snapshot->fru.size & 0xff;
            reply.data[1] = snapshot->fru.size >> 8;
            reply.data[2] = snapshot->fru_word_access;
            reply.data_len = 3;
        }
        break;
    case 0x0a11: {
        require(length == 4 && data[0] == 10 && snapshot->fru_completion == 0);
        const unsigned access_size = snapshot->fru_word_access ? 2 : 1;
        unsigned offset = (data[1] | ((unsigned)data[2] << 8)) * access_size;
        require(offset + data[3] <= snapshot->fru.size);
        if (snapshot->fru_read_limit && data[3] > snapshot->fru_read_limit) {
            ++fru_size_rejections;
            reply.ccode = 0xca;
            break;
        }
        require(data[3] % access_size == 0);
        if (exporting_fru) {
            require(data[3] != 0 && exported_bytes == offset);
            exported_bytes += data[3];
        }
        reply.data[0] = data[3] / access_size;
        memcpy(reply.data + 1, snapshot->fru.data + offset, data[3]);
        reply.data_len = 1 + data[3];
        break;
    }
    default:
        require(0);
    }
    return &reply;
}

static struct ipmi_rs *respond_sel_sdr(struct ipmi_intf *intf, struct ipmi_rq *request) {
    if (request->msg.netfn == IPMI_NETFN_STORAGE &&
        (request->msg.cmd == IPMI_CMD_GET_SEL_INFO || request->msg.cmd == IPMI_CMD_GET_SEL_ENTRY))
        return respond_sel(intf, request);
    return respond(intf, request);
}

int main(int argc, char **argv) {
    if (argc == 3 && strcmp(argv[1], "chassis") == 0 && strcmp(argv[2], "status") == 0) {
        struct ipmi_intf offline = {
            .name = "offline-chassis", .open = deny_interface_open, .sendrecv = respond_chassis_status,
        };
        const int status = ipmi_chassis_main(&offline, 1, argv + 2);
        require(chassis_status_reads == 1);
        return status < 0 ? 1 : 0;
    }
    if (argc == 4 && strcmp(argv[1], "sel") == 0 && strcmp(argv[2], "readraw") == 0) {
        /* The zero fd is the handler's no-controller mode. Do not dispatch
           through ipmitool's main, which opens and probes interfaces first. */
        struct ipmi_intf offline = {
            .name = "offline-sel", .fd = 0,
            .open = deny_interface_open, .sendrecv = deny_interface_exchange,
        };
        return ipmi_sel_main(&offline, 2, argv + 2) < 0 ? 1 : 0;
    }
    if (argc >= 4 && strcmp(argv[1], "sel") == 0 &&
        (strcmp(argv[2], "list") == 0 || strcmp(argv[2], "elist") == 0)) {
        require(argc == 4 || (argc == 5 && strcmp(argv[4], "-c") == 0));
        const int extended = strcmp(argv[2], "elist") == 0;
        struct ipmi_intf offline = {
            .name = "offline-sel", .fd = 0, .my_addr = 0x20, .target_addr = 0x20,
            .max_response_data_size = 32, .open = deny_interface_open,
            .sendrecv = extended ? respond_sel_sdr : respond_sel,
        };
        repository_only = extended;
        csv_output = argc == 5;
        return ipmi_sel_main(&offline, 2, argv + 2) < 0 ? 1 : 0;
    }
    require(argc >= 4);
    unsigned index = (unsigned)strtoul(argv[1], NULL, 10);
    require(index < sizeof(snapshots) / sizeof(snapshots[0]));
    snapshot = &snapshots[index];
    struct ipmi_intf intf = { .name = "memory", .my_addr = 0x20, .target_addr = 0x20,
                              .max_response_data_size = 32, .open = deny_interface_open, .sendrecv = respond };
    int status;
    if (argc == 5 && strcmp(argv[2], "sdr") == 0 && strcmp(argv[3], "dump") == 0) {
        exporting_sdr = 1;
        status = ipmi_sdr_main(&intf, 2, argv + 3);
        require(sensor_reads == 0 && fru_info_reads == 0 &&
                exported_records == sizeof(records) / sizeof(records[0]));
    } else if (argc >= 5 &&
               ((strcmp(argv[2], "sdr") == 0 && strcmp(argv[3], "get") == 0) ||
                (strcmp(argv[2], "sensor") == 0 && strcmp(argv[3], "reading") == 0))) {
        /* Never enter the reference's empty-repository rebuild path. */
        require(sizeof(records) > 0);
        listing_sensors = 1;
        csv_output = strcmp(argv[argc - 1], "-c") == 0;
        const int nargs = argc - 3 - csv_output;
        if (strcmp(argv[2], "sdr") == 0) {
            require(nargs == 2);
            status = ipmi_sdr_main(&intf, nargs, argv + 3);
        } else {
            require(nargs >= 2);
            status = ipmi_sensor_main(&intf, nargs, argv + 3);
        }
        require(sensor_reads == sizeof(sensor_list_readings) / sizeof(sensor_list_readings[0]));
    } else if (argc >= 5 && strcmp(argv[2], "sdr") == 0 && strcmp(argv[3], "elist") == 0 &&
               (strcmp(argv[4], "mcloc") == 0 || strcmp(argv[4], "generic") == 0)) {
        require(argc == 5 || (argc == 6 && strcmp(argv[5], "-c") == 0));
        repository_only = 1;
        csv_output = argc == 6;
        status = ipmi_sdr_main(&intf, 2, argv + 3);
    } else if (strcmp(argv[2], "sdr") == 0) {
        require((argc == 5 || (argc == 6 && strcmp(argv[5], "-c") == 0)) &&
                strcmp(argv[3], "elist") == 0 && strcmp(argv[4], "all") == 0);
        const size_t expected_reads = sizeof(sensor_list_readings) / sizeof(sensor_list_readings[0]);
        listing_sensors = expected_reads > 0;
        csv_output = argc == 6;
        status = ipmi_sdr_main(&intf, 2, argv + 3);
        require(sensor_reads == (listing_sensors ? expected_reads : 1) && fru_info_reads == 0);
    } else if (argc == 5 && strcmp(argv[2], "sensor") == 0 &&
               strcmp(argv[3], "list") == 0 && strcmp(argv[4], "-c") == 0) {
        listing_sensors = 1;
        csv_output = 1;
        status = ipmi_sensor_main(&intf, 1, argv + 3);
        require(sensor_reads == sizeof(sensor_list_readings) / sizeof(sensor_list_readings[0]));
    } else if (argc == 6 && strcmp(argv[2], "fru") == 0 &&
               strcmp(argv[3], "read") == 0 && strcmp(argv[4], "10") == 0) {
        /* The runner supplies a new temporary output path and a complete
           synthetic byte-access image or an Area Info failure. */
        exporting_fru = 1;
        status = ipmi_fru_main(&intf, 3, argv + 3);
        require(sensor_reads == 0 && fru_info_reads == 1 && exported_bytes == snapshot->fru.size);
    } else if (argc >= 5 && strcmp(argv[2], "fru") == 0 &&
               strcmp(argv[3], "print") == 0 && strcmp(argv[4], "10") == 0) {
        require(argc == 5 || (argc == 6 && strcmp(argv[5], "-v") == 0));
        printing_fru = 1;
        verbose = argc == 6;
        status = ipmi_fru_main(&intf, 2, argv + 3);
        require(fru_info_reads == 1);
        if (snapshot->fru_read_limit)
            require(fru_size_rejections > 0);
    } else {
        require(argc == 4 && strcmp(argv[2], "fru") == 0 && strcmp(argv[3], "print") == 0);
        status = ipmi_fru_main(&intf, 1, argv + 3);
        require(sensor_reads == 0 && fru_info_reads == 2);
    }
    return status < 0 ? 1 : 0;
}
