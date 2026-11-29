package com.educore.security;

import com.educore.common.web.ProblemResponseWriter;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpFilter;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.http.HttpStatus;

import java.io.IOException;

/**
 * The HTTPS requirement of the application chain ({@code educore.security.https.required}). A request that is
 * not secure ({@link HttpServletRequest#isSecure()}: TLS on this server, or {@code X-Forwarded-Proto: https}
 * from a trusted proxy applied by the RemoteIpValve) is answered 403 {@code request/https-required} instead of
 * being redirected: an API client must not have its method, body and {@code Authorization} header replayed by
 * a redirect, and browsers are redirected to HTTPS by the reverse proxy before they reach the API.
 * <p>
 * Runs on every dispatch, in the slot Spring Security reserves for its own transport filter (before the
 * security context, the header writer, CORS and authentication). Not a Spring bean: {@code SecurityConfig}
 * adds one instance to the application filter chain only.
 */
final class HttpsRequiredFilter extends HttpFilter {

    private final transient ProblemResponseWriter writer;

    HttpsRequiredFilter(ProblemResponseWriter writer) {
        this.writer = writer;
    }

    @Override
    protected void doFilter(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws IOException, ServletException {
        if (request.isSecure()) {
            chain.doFilter(request, response);
            return;
        }
        // This answer is written before Spring Security's header writer runs: set the policy here too.
        SecurityHeaders.writeNonHstsHeaders(response);
        writer.write(request, response, HttpStatus.FORBIDDEN, SecurityHeaders.HTTPS_REQUIRED,
                SecurityHeaders.HTTPS_REQUIRED_TITLE);
    }
}
