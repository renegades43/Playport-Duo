// SPDX-License-Identifier: GPL-3.0-or-later
// Query only registrations on this phone. Never follow a LAN peer's hostname.
// Resolve the phone’s own service on a worker, away from the UI.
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

// On a changing network a route can precede the service behind it. Check
// transport only, without sending credentials. The helper still checks JIT.
#include <errno.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <unistd.h>

static int pairing_accepts(int fd, const struct sockaddr_in *target) {
    if (fcntl(fd, F_SETFL, O_NONBLOCK) < 0) return 0;
    if (connect(fd, (const struct sockaddr *)target, sizeof(*target)) < 0) {
        if (errno != EINPROGRESS) return 0;
        struct pollfd pending = { .fd = fd, .events = POLLOUT };
        if (poll(&pending, 1, ntohs(target->sin_port) == 62078 ? 400 : 650) != 1 || !(pending.revents & POLLOUT)) return 0;
        int error = 0;
        socklen_t length = sizeof(error);
        if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) < 0 || error) return 0;
    }
    // Madeira's lockdownd check is transport-only. It may close immediately.
    if (ntohs(target->sin_port) == 62078) return 1;
    // A local proxy may accept and immediately close while it starts up.
    struct pollfd early = { .fd = fd, .events = POLLIN };
    int n = poll(&early, 1, 200);
    if (!n) return 1;
    char peek;
    return n > 0 && (early.revents & POLLIN) && recv(fd, &peek, 1, MSG_PEEK) > 0;
}

#include <net/if.h>
#include <string.h>

int playport_loop_accepts(const char *interface_name, uint16_t port) {
    if (!interface_name || strncmp(interface_name, "utun", 4) || port < 49152) return 0;
    unsigned index = if_nametoindex(interface_name);
    if (!index) return 0;
    struct sockaddr_in target = { .sin_len = sizeof(target), .sin_family = AF_INET,
                                  .sin_port = htons(port) };
    if (inet_pton(AF_INET, "10.7.0.1", &target.sin_addr) != 1) return 0;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return 0;
    // Never fall through to a physical network if the tunnel disappears.
    int ok = setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, sizeof(index)) == 0 &&
             pairing_accepts(fd, &target);
    close(fd);
    return ok;
}
