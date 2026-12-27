requires 'isa'; # To support perls older than 5.32
requires 'Feature::Compat::Try';
requires 'Future::AsyncAwait', '0.38'; # Object::Pad compatibility
requires 'File::Share';
requires 'HTTP::Tiny';
requires 'JSON::MaybeXS';
requires 'Metrics::Any';
requires 'Object::Pad', '0.74'; # For //= field initialisers
requires 'OpenTelemetry', '0.030'; # For internal_logger
requires 'Path::Tiny';
requires 'Syntax::Keyword::Dynamically';
requires 'Syntax::Keyword::Match';
requires 'Time::Piece';
requires 'Type::Tiny', '1.004000';
requires 'Types::Common::Numeric', '1.004000'; # In Type-Tiny, for IntRange
requires 'Types::Standard', '1.004000'; # In Type-Tiny

recommends 'Compress::Zlib';
recommends 'Google::ProtocolBuffers::Dynamic';
recommends 'Type::Tiny::XS'; # Faster type checks

on test => sub {
    requires 'Test2::V0';
};
