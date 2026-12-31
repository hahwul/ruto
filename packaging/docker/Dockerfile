FROM crystallang/crystal:1.22.3-alpine AS build
WORKDIR /src
COPY src/ src/
RUN crystal build src/ruto.cr --release --no-debug --static -o /ruto

FROM alpine:3.23
COPY --from=build /ruto /usr/local/bin/ruto
WORKDIR /work
ENTRYPOINT ["ruto"]
