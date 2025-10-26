FROM quay.io/biocontainers/arriba:2.5.1--h87b9561_0

USER root
RUN python -m ensurepip && \
    pip install --no-cache-dir awscli

CMD ["bash"]