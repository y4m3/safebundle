# Docker environment: age + ssss + Argon2id for encryption and secret sharing
FROM ubuntu:22.04

# Set timezone non-interactively
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Asia/Tokyo

# Install required packages
RUN apt-get update && apt-get install -y \
    age \
    ssss \
    argon2 \
    expect \
    openssl \
    jq \
    coreutils \
    vim \
    curl \
    git \
    ca-certificates \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Set working directory
WORKDIR /workspace

# Security: default umask 077
RUN echo 'umask 077' >> /etc/bash.bashrc

# Non-root user (security best practice)
RUN useradd -m -s /bin/bash worker && \
    chown -R worker:worker /workspace

USER worker

# Default command
CMD ["/bin/bash"]
