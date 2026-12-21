/* Integration test with real libslirp and virtio rings. No external network needed.
   cc -Icore -Idevices -Ihost tests/test_net_dhcp.c devices/{virtio,virtio_net}.c \
      host/net_slirp.c $(pkg-config --cflags --libs slirp) -pthread -o build/test_net_dhcp */
#include "net_slirp.h"
#include "net_wait.h"
#include "dns_proxy.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static uint8_t ram[16384];
static const uint8_t mac[] = {2, 3, 4, 5, 6, 7};
void *hv_phys_ptr(HvMachine *m, uint64_t a, uint64_t n) {
    return a <= sizeof ram && n <= sizeof ram - a ? ram + a : NULL;
}
void hv_pci_init(HvPciDev *d, uint16_t a, uint16_t b, uint32_t c, uint16_t e, uint16_t f) {}
void hv_pci_add_bar(HvPciDev *d, int b, uint64_t s, int w) {}
int hv_pcie_attach(HvPcie *p, HvPciDev *d) { return 0; }
void hv_pci_set_intx(HvPciDev *d, int level) {}
void hv_dma_written(HvMachine *m, uint64_t pa, uint64_t len) {}
void hv_machine_wake(HvMachine *m) {}
void hv_dns_proxy_start(void) {}
void hv_dns_proxy_retry(void) {}
void hv_dns_proxy_stop(void) {}
int hv_dns_proxy_take(const uint8_t *p, uint32_t n, HvDnsSend send) { return 0; }
void hv_net_wait_reset(void) {}
int hv_net_wait(struct pollfd *p, int n, int ms, HvNetWaitStats *s) { return poll(p, n, ms); }

static void post(HvVirtq *q, uint64_t address, uint32_t length, uint16_t flags) {
    uint8_t *desc = ram + q->desc;
    memcpy(desc, &address, 8);
    memcpy(desc + 8, &length, 4);
    memcpy(desc + 12, &flags, 2);
    uint16_t next = q->last_avail + 1;
    memcpy(ram + q->avail + 2, &next, 2);
}

static void exchange(HvVirtioNet *net, int request, int padded) {
    HvVirtio *v = &net->vio;
    uint8_t *tx = ram + 4096, *eth = tx + 12, *ip = eth + 14, *udp = ip + 20, *boot = udp + 8;
    memset(tx, 0, 2048);
    memset(eth, 255, 6);
    memcpy(eth + 6, mac, 6);
    eth[12] = 8;
    ip[0] = 0x45;
    ip[2] = 1; ip[3] = 72; /* 328 bytes */
    ip[8] = 64; ip[9] = 17;
    memset(ip + 16, 255, 4);
    unsigned sum = 0;
    for (int i = 0; i < 20; i += 2) sum += ip[i] * 256 + ip[i+1];
    while (sum >> 16) sum = (sum & 65535) + (sum >> 16);
    ip[10] = ~sum >> 8; ip[11] = ~sum;
    udp[1] = 68; udp[3] = 67; udp[4] = 1; udp[5] = 52;
    boot[0] = 1; boot[1] = 1; boot[2] = 6; boot[4] = 42;
    memcpy(boot + 28, mac, 6);
    uint8_t opts[] = {99,130,83,99,53,1,request ? 3 : 1,50,4,10,0,2,15,54,4,10,0,2,2,255};
    if (!request) opts[7] = 255;
    memcpy(boot + 236, opts, sizeof opts);
    if (v->driver_features & 1) {
        tx[0] = 1; tx[6] = 34; tx[8] = 6; /* NEEDS_CSUM */
    }
    post(&v->q[1], 4096, 12 + 342 + padded, 0);
    v->notify(v, 1);
    usleep(20000);
    hv_net_poll(); /* guest hasn't posted its RX buffer yet */
    memset(ram + 8192, 0, 2048);
    post(&v->q[0], 8192, 2048, 2);
    for (int i = 0; i < 200 && !ram[8192 + 12 + 42]; i++) {
        hv_net_poll();
        usleep(1000);
    }
    uint8_t *reply = ram + 8192 + 12 + 42;
    assert(reply[0] == 2 && reply[4] == 42);
    assert(!memcmp(reply + 16, (uint8_t[]){10,0,2,15}, 4));
    assert(reply[240] == 53 && reply[242] == (request ? 5 : 2));
}

int main(void) {
    static HvMachine machine;
    for (int compat = 0; compat <= 1; compat++) {
        setenv("HV_NET_COMPAT", compat ? "1" : "0", 1);
        HvVirtioNet *net = hv_virtio_net_create(&machine, NULL, mac);
        HvVirtio *v = &net->vio;
        assert(net->compat == compat);
        assert(!!(v->features & 1) == !compat);
        v->driver_features = v->features;
        v->status = 4;
        for (int i = 0; i < 2; i++)
            v->q[i] = (HvVirtq){.enabled=1,.size=8,.desc=128+i*512,.avail=288+i*512,.used=352+i*512};
        assert(!hv_net_attach(&machine, net));
        exchange(net, 0, 0);
        exchange(net, 1, 0);
        puts("DHCP lease OK");
        exchange(net, 0, 2);
        exchange(net, 1, 2);
        puts("padded DHCP lease OK");
        assert(net->dhcp_tx == 4 && net->dhcp_rx == 4 && !net->rx_dropped);
        if (compat) {
            /* Three unanswered requests trigger a single automatic link cycle. */
            hv_net_poll();
            net->dhcp_tx += 3;
            hv_net_poll();
            assert(v->config[6]);
            sleep(11);
        } else {
            hv_net_renew();
        }
        hv_net_poll();
        assert(!v->config[6]);
        usleep(1550000);
        hv_net_poll();
        assert(v->config[6]);
        exchange(net, 0, 0);
        exchange(net, 1, 0);
        puts("DHCP after reconnect OK");
        hv_net_detach();
        free(net);
        memset(ram, 0, sizeof ram);
    }
}
