// Logs every attempt by a process to reach the network, however short.
// Injected with DYLD_INSERT_LIBRARIES into an app in the simulator; writes to
// the file named by NETLOG. See README.md.
#include <arpa/inet.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static void note(const char *format, ...) {
    const char *path = getenv("NETLOG");
    if (!path) return;
    char line[512];
    va_list args;
    va_start(args, format);
    int n = vsnprintf(line, sizeof line - 1, format, args);
    va_end(args);
    if (n > (int)sizeof line - 2) n = sizeof line - 2;
    line[n++] = '\n';
    int f = open(path, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (f >= 0) { write(f, line, n); close(f); }
}

__attribute__((constructor)) static void loaded(void) {
    note("loaded in %s pid %d", getprogname(), getpid());
}

// AF_UNIX and the like stay on the machine, so only internet addresses count.
static void note_address(const char *call, const struct sockaddr *a) {
    char host[INET6_ADDRSTRLEN] = "";
    if (!a) return;
    if (a->sa_family == AF_INET) {
        const struct sockaddr_in *v4 = (const void *)a;
        inet_ntop(AF_INET, &v4->sin_addr, host, sizeof host);
        note("%s %s:%d", call, host, ntohs(v4->sin_port));
    } else if (a->sa_family == AF_INET6) {
        const struct sockaddr_in6 *v6 = (const void *)a;
        inet_ntop(AF_INET6, &v6->sin6_addr, host, sizeof host);
        note("%s [%s]:%d", call, host, ntohs(v6->sin6_port));
    }
}

static int my_connect(int s, const struct sockaddr *a, socklen_t n) {
    note_address("connect", a);
    return connect(s, a, n);
}
static int my_connectx(int s, const sa_endpoints_t *e, sae_associd_t i, unsigned f,
                       const struct iovec *v, unsigned c, size_t *l, sae_connid_t *d) {
    if (e) note_address("connectx", e->sae_dstaddr);
    return connectx(s, e, i, f, v, c, l, d);
}
static ssize_t my_sendto(int s, const void *b, size_t n, int f, const struct sockaddr *a, socklen_t l) {
    note_address("sendto", a);
    return sendto(s, b, n, f, a, l);
}
static ssize_t my_sendmsg(int s, const struct msghdr *m, int f) {
    if (m) note_address("sendmsg", m->msg_name);
    return sendmsg(s, m, f);
}
static int my_getaddrinfo(const char *h, const char *p, const struct addrinfo *i, struct addrinfo **r) {
    note("getaddrinfo %s", h ? h : "-");
    return getaddrinfo(h, p, i, r);
}

// Network.framework, which URLSession uses too.
extern void nw_connection_start(void *connection);
static void my_nw_connection_start(void *connection) {
    note("nw_connection_start");
    nw_connection_start(connection);
}

#define INTERPOSE(mine, original) \
    __attribute__((used, section("__DATA,__interpose"))) static const struct { \
        const void *a, *b; } pair_##mine = {(const void *)mine, (const void *)original}
INTERPOSE(my_connect, connect);
INTERPOSE(my_connectx, connectx);
INTERPOSE(my_sendto, sendto);
INTERPOSE(my_sendmsg, sendmsg);
INTERPOSE(my_getaddrinfo, getaddrinfo);
INTERPOSE(my_nw_connection_start, nw_connection_start);
