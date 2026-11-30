# 0040. Dependency baseline: Spring Boot 4.1 and matching libraries

- Status: Accepted
- Date: 2026-11-29
- Original decision: D-NEW-94

## Context

[ADR 0012](0012-dependency-baseline-spring-boot-3-5.md) left the Boot 4 migration for later. Spring Framework 6.2
receives no further fixes for some findings (CVE-2026-47884 and CVE-2026-47890 were fixed in 7.0.9 only and had to
be suppressed in `.github/trivy/trivyignore.yaml`), and several security overrides in `pom.xml` (Tomcat, Jackson,
the PostgreSQL driver, HttpClient 5, Bouncy Castle) were needed only because the Boot 3.5 BOM lagged behind.

## Decision

Versions were checked on Maven Central on 2026-11-29 and set to:

- Spring Boot parent 4.1.3 (newest 4.1.x; Spring Framework 7.0, Spring Security 7.1, Spring Batch 6.0, Spring
  Integration 7.1, Hibernate ORM 7.4, Jackson 3.1, Tomcat 11, Testcontainers 2);
- Spring Cloud BOM 2025.1.5 (OpenFeign 5.0.4). Its compatibility check accepts Boot 4.0.x and 4.1.x; the
  2026.0 train accepts Boot 4.2.x only;
- springdoc-openapi 3.2.1;
- jjwt 0.12.7 with `jjwt-jackson`. jjwt has no Jackson 3 binding, so `jjwt-jackson` keeps Jackson 2
  (`jackson-databind` 2.21.x, managed by the Boot BOM) on the runtime classpath for token serialisation only;
  the application itself (Spring MVC, `ProblemResponseWriter`, webhooks, reports) uses Jackson 3. Switching jjwt
  to Gson or org.json would change the serialised claims for no security gain;
- every security override in `pom.xml` is removed: the Boot and Cloud BOMs now ship the same or newer versions.

Migration choices that keep the behaviour of the 3.5 build:

- Modular starters: `spring-boot-starter-webmvc`, `spring-boot-starter-flyway`, `spring-boot-starter-batch-jdbc`
  (the plain Batch starter no longer stores metadata in the database), and the matching `-test` starters.
- `spring.jackson.use-jackson2-defaults: true`: request binding and response bodies keep Boot's Jackson 2
  defaults (property order, date format). `StrictJsonConfig` is a `JsonMapperBuilderCustomizer` with the same
  rules; `FAIL_ON_NUMBERS_FOR_ENUMS` is now `EnumFeature.FAIL_ON_NUMBERS_FOR_ENUMS`.
- Spring Security 7 removed channel security (`requiresChannel`). `HttpsRequiredFilter` takes its slot in the
  application filter chain and answers a request that is not secure with 403 `request/https-required`, as before;
  Security's own `redirectToHttps` was not used because it redirects.
- `spring.web.error.include-*` replaces `server.error.include-*` (the old keys are no longer bound).
  Liveness and readiness health groups, enabled by default in Boot 4, stay disabled.
- `ProdStartupGuard` is registered under `org.springframework.boot.EnvironmentPostProcessor`.
- Spring Batch 6 renamed `BATCH_JOB_SEQ` to `BATCH_JOB_INSTANCE_SEQ` (`V43`). Import jobs are started through
  `JobOperator`. The fault-tolerant chunk step keeps the 5.x builder (`chunk(size, transactionManager)`), whose
  semantics are unchanged; `throttleLimit` was removed, so at most four chunks of a step run at once.

## Consequences

Positive:

- Spring Framework 7 fixes; the two Trivy suppressions are deleted and `pom.xml` carries no version overrides.
- One JSON library for the application code; tests read JSON with Jackson 3 as well.

Negative:

- Jackson 2 stays on the runtime classpath until jjwt offers a Jackson 3 binding.
- `educore.ingestion.threads` above 4 no longer adds concurrency (the default is 4).
- The fault-tolerant chunk step uses a builder that Spring Batch 6 deprecates; moving to the new chunk-oriented
  step is a separate change because its skip and concurrency model differ.

Update 2026-11-30: Boot 4.2.0 and Spring Cloud 2026.0.0 (OpenFeign 5.1.0) are adopted together. Each one alone
fails Spring Cloud's compatibility check at context start-up, so they are always bumped in the same change
(`.github/dependabot.yml` groups them).

Revert: set the parent version, `spring-cloud.version` and `springdoc.version` back, restore the 3.x starters and
the overrides in `pom.xml`, revert the Jackson 3 and Batch 6 imports, `HttpsRequiredFilter` and `V43`.

## References

- [`pom.xml`](../../pom.xml)
- [`src/main/java/com/educore/security/HttpsRequiredFilter.java`](../../src/main/java/com/educore/security/HttpsRequiredFilter.java)
- [`src/main/java/com/educore/common/web/StrictJsonConfig.java`](../../src/main/java/com/educore/common/web/StrictJsonConfig.java)
- [`src/main/resources/db/migration/V43__spring_batch_6_sequence.sql`](../../src/main/resources/db/migration/V43__spring_batch_6_sequence.sql)
- [`.github/trivy/trivyignore.yaml`](../../.github/trivy/trivyignore.yaml)
