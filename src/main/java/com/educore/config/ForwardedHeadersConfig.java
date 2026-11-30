package com.educore.config;

import com.educore.security.TrustedProxies;
import org.springframework.boot.tomcat.RemoteIp;
import org.springframework.boot.tomcat.servlet.TomcatServletWebServerFactory;
import org.springframework.boot.web.server.WebServerFactoryCustomizer;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.Ordered;

/**
 * {@code server.forward-headers-strategy=native} installs Tomcat's {@code RemoteIpValve}, which by default
 * trusts every private, loopback and link-local peer. This customizer narrows it to exactly
 * {@code educore.ipaccess.trusted-proxies}: only such a peer can change the request's remote address
 * ({@code X-Forwarded-For}) or scheme ({@code X-Forwarded-Proto}, which {@code requiresSecure} relies on).
 * With no trusted proxy configured, the valve trusts no peer.
 *
 * <p>Since Spring Boot 4.2 the valve is built when the server starts, from the factory's {@link RemoteIp}
 * settings, so the proxy list is set there (keeping the configured header names); it is no longer an engine
 * valve that a customizer could change. The customizer runs after Spring Boot's own Tomcat customizer, which
 * fills in those settings from {@code server.tomcat.remoteip.*}.
 */
@Configuration(proxyBeanMethods = false)
public class ForwardedHeadersConfig {

    @Bean
    WebServerFactoryCustomizer<TomcatServletWebServerFactory> trustedProxyRemoteIpValve(TrustedProxies trustedProxies) {
        return new TrustedProxyValveCustomizer(trustedProxies.toTomcatRegex());
    }

    static final class TrustedProxyValveCustomizer
            implements WebServerFactoryCustomizer<TomcatServletWebServerFactory>, Ordered {

        private final String internalProxies;

        TrustedProxyValveCustomizer(String internalProxies) {
            this.internalProxies = internalProxies;
        }

        @Override
        public void customize(TomcatServletWebServerFactory factory) {
            RemoteIp current = factory.getRemoteIp() != null ? factory.getRemoteIp() : RemoteIp.DEFAULTS;
            // An empty internal-proxies pattern makes the valve trust no peer; no "trusted" (non-internal) hops.
            factory.setRemoteIp(new RemoteIp(current.header(),
                    new RemoteIp.Proxies(internalProxies, null), current.usage()));
        }

        @Override
        public int getOrder() {
            return Ordered.LOWEST_PRECEDENCE;
        }
    }
}
