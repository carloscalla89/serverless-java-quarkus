package com.mitocode.system.frauddetectorservice.infrastructure.filter;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.jboss.logmanager.MDC;

import jakarta.annotation.Priority;
import jakarta.ws.rs.Priorities;
import jakarta.ws.rs.container.ContainerRequestContext;
import jakarta.ws.rs.container.ContainerRequestFilter;
import jakarta.ws.rs.container.ContainerResponseContext;
import jakarta.ws.rs.container.ContainerResponseFilter;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.UriInfo;
import jakarta.ws.rs.ext.Provider;
import lombok.extern.slf4j.Slf4j;

// Loguea [START]/[END] de cada request y propaga el traceparent W3C al MDC.
@Slf4j
@Provider
@Priority(Priorities.USER)
public class RequestResponseLoggingFilter implements ContainerRequestFilter, ContainerResponseFilter {

    private static final Pattern TRACEPARENT_PATTERN =
            Pattern.compile("^00-([0-9a-f]{32})-[0-9a-f]{16}-[0-9a-f]{2}$");

    @Context
    UriInfo uriInfo;

    @Override
    public void filter(ContainerRequestContext requestContext) {
        String traceId = extractTraceId(requestContext.getHeaderString("traceparent"));
        if (traceId != null) {
            MDC.put("traceId", traceId);
        }
        log.info("[START] - REQUEST - {} {}", requestContext.getMethod(), uriInfo.getRequestUri().getPath());
    }

    @Override
    public void filter(ContainerRequestContext requestContext, ContainerResponseContext responseContext) {
        try {
            log.info("[END] - RESPONSE - {} {} -> {}",
                    requestContext.getMethod(), uriInfo.getRequestUri().getPath(), responseContext.getStatus());
        } finally {
            MDC.remove("traceId");
        }
    }

    private static String extractTraceId(String traceParent) {
        if (traceParent == null) {
            return null;
        }
        Matcher matcher = TRACEPARENT_PATTERN.matcher(traceParent);
        return matcher.matches() ? matcher.group(1) : null;
    }
}
