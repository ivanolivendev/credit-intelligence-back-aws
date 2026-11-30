package com.creditintelligence.core;

import java.util.Collection;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import org.springframework.core.convert.converter.Converter;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.oauth2.jwt.Jwt;

final class CognitoAuthoritiesConverter implements Converter<Jwt, Collection<GrantedAuthority>> {
    @Override
    public Collection<GrantedAuthority> convert(Jwt jwt) {
        Object groups = jwt.getClaim("cognito:groups");
        if (!(groups instanceof Collection<?> values)) {
            return List.of();
        }
        Set<GrantedAuthority> authorities = new LinkedHashSet<>();
        for (Object value : values) {
            if ("analyst".equals(value)) {
                authorities.add(new SimpleGrantedAuthority("ROLE_ANALYST"));
            }
            if ("admin".equals(value)) {
                authorities.add(new SimpleGrantedAuthority("ROLE_ADMIN"));
            }
        }
        return List.copyOf(authorities);
    }
}
