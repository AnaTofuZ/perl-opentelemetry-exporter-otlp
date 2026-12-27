#!/usr/bin/env perl

use Test2::Require::Module 'Google::ProtocolBuffers::Dynamic';
use Test2::V0 -target => 'OpenTelemetry::Exporter::OTLP::Encoder::Protobuf';

use experimental 'signatures';

use JSON::MaybeXS;
use OpenTelemetry::Proto;
use OpenTelemetry::Constants
    'INVALID_SPAN_ID',
    'HEX_INVALID_SPAN_ID',
    -trace_export,
    -span_kind,
    -span_status;
use OpenTelemetry::Trace::SpanContext;
use OpenTelemetry::Trace::Span::Status;
use Types::Standard qw( Int Str );

my $scope_mock = mock 'Local::Scope' => add => [
    new                => sub ( $class, %data ) { bless \%data, $class },
    dropped_attributes => 0,
    version            => '',
    name               => sub { shift->{name} //= 'SCOPE' },
    attributes         => sub { +{} },
];

my $resource_mock = mock 'Local::Resource' => add => [
    new                => sub ( $class, %data ) { bless \%data, $class },
    dropped_attributes => 0,
    schema_url         => 'https://foo.bar',
    attributes         => sub { shift->{attributes} //= {} },
];

my $a_scope = Local::Scope->new( name => 'A' );
my $b_scope = Local::Scope->new( name => 'B' );

my $a_resource = Local::Resource->new( attributes => { name => 'A' } );
my $b_resource = Local::Resource->new( attributes => { name => 'B' } );

subtest 'Spans' => sub {
    my $span_mock = mock 'OpenTelemetry::SDK::Trace::Span::Readable' => add => [
        attributes         => sub { {} },
        dropped_attributes => 0,
        dropped_events     => 0,
        dropped_links      => 0,
        end_timestamp      => 100,
        events             => sub { },
        hex_parent_span_id => sub { HEX_INVALID_SPAN_ID },
        hex_span_id        => sub { shift->{context}->hex_span_id },
        hex_trace_id       => sub { shift->{context}->hex_trace_id },
        kind               => sub { SPAN_KIND_INTERNAL },
        links              => sub { },
        name               => sub { shift->{name} //= 'X' },
        parent_span_id     => sub { INVALID_SPAN_ID },
        span_id            => sub { shift->{context}->span_id },
        start_timestamp    => time,
        status             => sub { OpenTelemetry::Trace::Span::Status->ok },
        trace_flags        => sub { shift->{context}->trace_flags },
        trace_id           => sub { shift->{context}->trace_id },
        trace_state        => sub { shift->{context}->trace_state },
        new => sub ( $class, %data ) {
            $data{context} //= OpenTelemetry::Trace::SpanContext->new;
            bless \%data, $class;
        },
        instrumentation_scope => sub {
            shift->{scope} //= mock {} => add => [
                attributes         => sub { {} },
                dropped_attributes => 0,
                name               => 'X',
                version            => '',
            ];
        },
        resource => sub {
            shift->{resource} //= mock {} => add => [
                attributes         => sub { +{} },
                dropped_attributes => 0,
                schema_url         => '',
            ];
        },
    ];

    my $encoded = CLASS->new->encode([
        OpenTelemetry::SDK::Trace::Span::Readable->new(
            scope    => $a_scope,
            name     => 'A-A',
            resource => $a_resource,
        ),
        OpenTelemetry::SDK::Trace::Span::Readable->new(
            scope    => $a_scope,
            name     => 'A-B',
            resource => $b_resource,
        ),
        OpenTelemetry::SDK::Trace::Span::Readable->new(
            scope    => $b_scope,
            name     => 'B-A',
            resource => $a_resource,
        ),
        OpenTelemetry::SDK::Trace::Span::Readable->new(
            scope    => $b_scope,
            name     => 'B-B',
            resource => $b_resource,
        ),
    ]);

    my $decoded = OpenTelemetry::Proto::Collector::Trace::V1::ExportTraceServiceRequest
        ->decode($encoded);

    is decode_json($decoded->encode_json), {
        resourceSpans => array {
            prop size => 2;
            all_items {
                resource => {
                    attributes => array {
                        all_items {
                            key   => T,
                            value => in_set(
                                { stringValue => T },
                                { arrayValue  => T },
                            ),
                        };
                        etc; # attributes
                    },
                    droppedAttributesCount => DNE, # Missing if 0
                },
                schemaUrl => 'https://foo.bar',
                scopeSpans => array {
                    prop size => 2;
                    all_items {
                        scope => {
                            attributes             => DNE, # Missing if empty
                            droppedAttributesCount => DNE, # Missing if 0
                            name                   => match qr/[AB]/,
                            version                => DNE, # Missing if empty
                        },
                        spans => [
                            {
                                attributes             => DNE, # Missing if empty
                                droppedAttributesCount => DNE, # Missing if 0
                                droppedEventsCount     => DNE, # Missing if 0
                                droppedLinksCount      => DNE, # Missing if 0
                                endTimeUnixNano        => E,
                                events                 => DNE, # Missing if empty
                                kind                   => 'SPAN_KIND_INTERNAL',
                                links                  => DNE, # Missing if empty
                                name                   => match qr/[AB]-[AB]/,
                                spanId                 => match qr/[0-9a-zA-Z=+]+/,
                                startTimeUnixNano      => E,
                                traceId                => match qr/[0-9a-zA-Z=+]+/,
                                traceState             => DNE, # Missing if empty
                                status => {
                                    code    => 'STATUS_CODE_OK',
                                    message => DNE, # Missing if empty
                                },
                            },
                        ],
                    };
                    etc; # scope_spans
                },
            };
            etc; # resource_spans
        },
    };
};

subtest 'Logs' => sub {
    my $span_mock = mock 'OpenTelemetry::SDK::Logs::LogRecord' => add => [
        attributes            => sub { shift->{attributes} },
        body                  => sub { shift->{body} },
        dropped_attributes    => 0, # FIXME
        hex_span_id           => sub { shift->{context}->hex_span_id },
        hex_trace_id          => sub { shift->{context}->hex_trace_id },
        observed_timestamp    => sub { shift->{observed_timestamp} },
        severity_number       => sub { shift->{severity_number} },
        severity_text         => sub { shift->{severity_text} },
        span_id               => sub { shift->{context}->span_id },
        timestamp             => sub { shift->{timestamp} },
        trace_flags           => sub { shift->{context}->trace_flags },
        trace_id              => sub { shift->{context}->trace_id },
        trace_state           => sub { shift->{context}->trace_state },
        instrumentation_scope => sub {
            shift->{scope} //= mock {} => add => [
                attributes         => sub { {} },
                dropped_attributes => 0,
                name               => 'X',
                version            => '',
            ];
        },
        resource => sub {
            shift->{resource} //= mock {} => add => [
                attributes         => sub { +{} },
                dropped_attributes => 0,
                schema_url         => '',
            ];
        },
        new => sub ( $class, %data ) {
            $data{observed_timestamp} = time;
            $data{context} //= OpenTelemetry::Trace::SpanContext->new;
            $data{body}            //= 'Something happened';
            $data{severity_text}   //= 'WARN';
            $data{severity_number} //= 13;
            bless \%data, $class;
        },
    ];

    my $encoded = CLASS->new->encode([
        OpenTelemetry::SDK::Logs::LogRecord->new(
            scope     => $a_scope,
            body      => 'A-A',
            resource  => $a_resource,
            timestamp => time,
        ),
        OpenTelemetry::SDK::Logs::LogRecord->new(
            scope     => $a_scope,
            body      => 'A-B',
            resource  => $b_resource,
            timestamp => time,
        ),
        OpenTelemetry::SDK::Logs::LogRecord->new(
            scope    => $b_scope,
            body     => 'B-A',
            resource => $a_resource,
        ),
        OpenTelemetry::SDK::Logs::LogRecord->new(
            scope    => $b_scope,
            body     => 'B-B',
            resource => $b_resource,
        ),
    ]);

    my $decoded = OpenTelemetry::Proto::Collector::Logs::V1::ExportLogsServiceRequest
        ->decode($encoded);

    is decode_json($decoded->encode_json), {
        resourceLogs => array {
            prop size => 2;
            all_items {
                resource => {
                    attributes => array {
                        all_items {
                            key   => T,
                            value => in_set(
                                { stringValue => T },
                                { arrayValue  => T },
                            ),
                        };
                        etc; # attributes
                    },
                    droppedAttributesCount => DNE, # Missing if 0
                },
                schemaUrl => 'https://foo.bar',
                scopeLogs => array {
                    prop size => 2;
                    all_items {
                        scope => {
                            attributes             => DNE, # Missing if empty
                            droppedAttributesCount => DNE, # Missing if 0
                            name                   => match qr/[AB]/,
                            version                => DNE, # Missing if empty
                        },
                        logRecords => [
                            {
                                attributes             => DNE, # Missing if empty
                                body                   => {
                                    stringValue => match qr/[AB]-[AB]/,
                                },
                                droppedAttributesCount => DNE, # Missing if 0
                                flags                  => DNE, # Missing if 0
                                observedTimeUnixNano   => T,
                                severityNumber         => 'SEVERITY_NUMBER_WARN',
                                severityText           => 'WARN',
                                spanId                 => match qr/[0-9a-zA-Z=+]+/,
                                timeUnixNano           => in_set( T, DNE ),
                                traceId                => match qr/[0-9a-zA-Z=+]+/,
                            },
                        ],
                    };
                    etc; # scope_spans
                },
            };
            etc; # resource_spans
        },
    };
};

subtest 'Undefined values' => sub {
    my $encoder = CLASS->new;

    is $encoder->encode_anyvalue(undef), {},
        'An undefined value is an empty AnyValue';

    is $encoder->encode_anyvalue(''), { string_value => '' },
        'An empty string is distinct from an undefined value';

    is $encoder->encode_kvlist( { key => undef } ),
        [ { key => 'key', value => {} } ],
        'An undefined attribute value keeps its key';

    is $encoder->encode_arraylist( [ 'a', undef, 'b' ] ), [
        { string_value => 'a' },
        {},
        { string_value => 'b' },
    ], 'An undefined list element keeps its position';

    is $encoder->encode_kvlist( { key => { inner => undef } } ), [
        {
            key   => 'key',
            value => {
                kvlist_value => {
                    values => [ { key => 'inner', value => {} } ],
                },
            },
        },
    ], 'An undefined value nested in a kvlist is an empty AnyValue';

    is warnings { $encoder->encode_anyvalue(undef) }, [],
        'Encoding an undefined value does not warn';

    my $unsupported;
    is warnings {
        $unsupported = $encoder->encode_arraylist( [ 'a', \'b', 'c' ] )
    }, [ match qr/Unsupported ref while encoding: SCALAR/ ],
        'An unsupported ref still warns';

    is $unsupported, [
        { string_value => 'a' },
        {},
        { string_value => 'c' },
    ], 'An unsupported ref keeps its position in a list';

    ok lives {
        OpenTelemetry::Proto::Common::V1::AnyValue
            ->new_and_check( $encoder->encode_anyvalue(undef) )
    }, 'An empty AnyValue is accepted by the protobuf encoder';

    ok lives {
        OpenTelemetry::Proto::Common::V1::KeyValue
            ->new_and_check( $encoder->encode_kvlist( { key => undef } )->[0] )
    }, 'An empty AnyValue is accepted as a KeyValue value';
};

subtest 'Attribute types' => sub {
    my $encoder = CLASS->new;

    my $round_trip = sub ( $name, $value ) {
        my $class = 'OpenTelemetry::Proto::Common::V1::KeyValue';
        my ($data) = @{ $encoder->encode_attributes({ $name => $value }) };
        $class->decode( $class->new_and_check($data)->encode )->get_value;
    };

    is $round_trip->( 'server.port' => '80'  ), { int_value    => 80    }, 'Integer';
    is $round_trip->( 'server.port' => 'abc' ), { string_value => 'abc' }, 'Not an integer';
    is $round_trip->( 'server.port' => undef ), {}, 'Undefined';

    is $round_trip->( 'process.pid' => $_ ), { int_value => $_ }, "Integer limit $_"
        for '9223372036854775807', '-9223372036854775808';

    is $round_trip->( 'process.pid' => '-9223372036854775809' ),
        { string_value => '-9223372036854775809' }, 'Integer out of range';

    is $round_trip->( 'gen_ai.request.temperature' => '0.5' ), { double_value => 0.5 }, 'Double';
    is $round_trip->( 'exception.escaped' => 1 ), { bool_value => T }, 'True';
    is $round_trip->( 'exception.escaped' => 0 ), { bool_value => F }, 'False';

    is $round_trip->( 'pprof.scope.sample_type_order' => [ 1, '2' ] ), {
        array_value => { values => [ { int_value => 1 }, { int_value => 2 } ] },
    }, 'List';

    my $types = 'OpenTelemetry::Exporter::OTLP::AttributeTypes';
    $types->register( 'my.int' => Int, 'my.str' => Str );

    is $round_trip->( 'my.int' => '1' ), { int_value    => 1 }, 'Registered integer';
    is $round_trip->( 'my.str' => 1   ), { string_value => 1 }, 'Registered string';

    $types->disable_checks;
    is warnings {
        is $round_trip->( 'my.int' => 'abc' ), { int_value => 0 }, 'Without checks';
    }, [ match qr{"abc" isn't numeric} ], 'Warns about values that are not numbers';
    $types->enable_checks;
};

done_testing;
