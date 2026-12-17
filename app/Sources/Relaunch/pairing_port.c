// SPDX-License-Identifier: GPL-3.0-or-later
// Query only registrations on this phone. Never follow a LAN peer's hostname.
// Called on the serial JIT worker only after the default endpoint fails.
#include "relaunch.h"
#include <arpa/inet.h>
#include <dns_sd.h>
#include <poll.h>
#include <time.h>

struct lookup { DNSServiceRef resolve; uint16_t port; };

static void resolved(DNSServiceRef ref, DNSServiceFlags flags, uint32_t index,
                     DNSServiceErrorType error, const char *name, const char *host,
                     uint16_t port, uint16_t len, const unsigned char *txt, void *context) {
    if (!error) ((struct lookup *)context)->port = ntohs(port);
}

static void found(DNSServiceRef ref, DNSServiceFlags flags, uint32_t index,
                  DNSServiceErrorType error, const char *name, const char *type,
                  const char *domain, void *context) {
    struct lookup *lookup = context;
    if (error || !(flags & kDNSServiceFlagsAdd) || lookup->resolve) return;
    DNSServiceRef query = NULL;
    if (!DNSServiceResolve(&query, 0, kDNSServiceInterfaceIndexLocalOnly,
                           name, type, domain, resolved, context)) lookup->resolve = query;
}

static long long milliseconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return now.tv_sec * 1000LL + now.tv_nsec / 1000000;
}

uint16_t playport_local_pairing_port(void) {
    struct lookup lookup = {0};
    DNSServiceRef browse = NULL;
    if (DNSServiceBrowse(&browse, 0, kDNSServiceInterfaceIndexLocalOnly,
                         "_remotepairing._tcp", "local.", found, &lookup)) return 0;
    long long deadline = milliseconds() + 1500;
    while (!lookup.port) {
        DNSServiceRef query = lookup.resolve ? lookup.resolve : browse;
        struct pollfd fd = { .fd = DNSServiceRefSockFD(query), .events = POLLIN };
        int left = (int)(deadline - milliseconds());
        if (fd.fd < 0 || left <= 0 || poll(&fd, 1, left) <= 0 ||
            !(fd.revents & POLLIN) || DNSServiceProcessResult(query)) break;
    }
    if (lookup.resolve) DNSServiceRefDeallocate(lookup.resolve);
    DNSServiceRefDeallocate(browse);
    return lookup.port;
}
