package com.example.bidverse.Config;

import com.example.bidverse.Entity.User;
import com.example.bidverse.Repository.UserRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.CommandLineRunner;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;

@Component
public class HostAdminSeeder implements CommandLineRunner {

    private static final Logger log = LoggerFactory.getLogger(HostAdminSeeder.class);

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;

    @Value("${host.admin.email:}")
    private String hostAdminEmail;

    @Value("${host.admin.password:}")
    private String hostAdminPassword;

    @Value("${host.admin.name:Admin}")
    private String hostAdminName;

    @Value("${host.admin.phone:0000000000}")
    private String hostAdminPhone;

    public HostAdminSeeder(UserRepository userRepository, PasswordEncoder passwordEncoder) {
        this.userRepository = userRepository;
        this.passwordEncoder = passwordEncoder;
    }

    @Override
    public void run(String... args) {
        if (!StringUtils.hasText(hostAdminEmail) || !StringUtils.hasText(hostAdminPassword)) {
            log.warn("HOST_ADMIN_EMAIL/HOST_ADMIN_PASSWORD not set - skipping host account seeding.");
            return;
        }
        if (userRepository.findByEmail(hostAdminEmail).isPresent()) {
            return;
        }
        User host = new User();
        host.setName(hostAdminName);
        host.setEmail(hostAdminEmail);
        host.setPhone(hostAdminPhone);
        host.setPassword(passwordEncoder.encode(hostAdminPassword));
        host.setRole("host");
        userRepository.save(host);
        log.info("Seeded host account for {}", hostAdminEmail);
    }
}
