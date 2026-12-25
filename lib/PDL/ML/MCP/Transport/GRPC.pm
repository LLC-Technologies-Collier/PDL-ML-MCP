package PDL::ML::MCP::Transport::GRPC;

use 5.016;
use strict;
use warnings;
use Carp qw(croak);
use JSON::PP qw(encode_json decode_json);

our $VERSION = '0.002';

sub new {
    my ($class, %args) = @_;
    croak 'server => $mcp_server is required' unless defined $args{server};
    return bless {
        server       => $args{server},
        service_name => $args{service_name} // 'pdl.ml.mcp.v1.MCPService',
    }, $class;
}

sub service_name { $_[0]->{service_name} }

sub rpc_methods {
    my ($self) = @_;
    return {
        Initialize => sub { $self->handle_unary('initialize', $_[0]) },
        ListTools  => sub { $self->handle_unary('tools/list', $_[0]) },
        CallTool   => sub { $self->handle_unary('tools/call', $_[0]) },
    };
}

sub handle_unary {
    my ($self, $method, $payload) = @_;
    my $params = ref($payload) eq 'HASH'
        ? $payload
        : (defined $payload && length $payload ? decode_json($payload) : {});
    my $resp = $self->{server}->handle_message({
        jsonrpc => '2.0',
        id      => 1,
        method  => $method,
        params  => $params,
    });
    if ($resp->{error}) {
        croak 'gRPC MCP error (' . ($resp->{error}{code} // -32000) . '): ' . ($resp->{error}{message} // 'unknown');
    }
    return $resp->{result};
}

sub register_with_grpc_server {
    my ($self, $grpc_server) = @_;
    croak 'grpc_server object required' unless defined $grpc_server;
    my $methods = $self->rpc_methods;
    for my $rpc (sort keys %$methods) {
        my $full = '/' . $self->{service_name} . '/' . $rpc;
        if ($grpc_server->can('register_method')) {
            $grpc_server->register_method($full, $methods->{$rpc});
        } elsif ($grpc_server->can('add_handler')) {
            $grpc_server->add_handler($full, $methods->{$rpc});
        } else {
            croak 'grpc_server must implement register_method or add_handler';
        }
    }
    return 1;
}

1;

__END__

=head1 NAME

PDL::ML::MCP::Transport::GRPC - Model Context Protocol over gRPC

=head1 DESCRIPTION

Connects a L<PDL::ML::MCP::Server> to a gRPC server object. Payloads are JSON
text or hashrefs, not Protocol Buffers messages.

=head1 METHODS

=head2 new

=for ref

Wrap a Model Context Protocol server for gRPC.

=for usage

    my $grpc = PDL::ML::MCP::Transport::GRPC->new(server => $mcp_server);

C<service_name> changes the gRPC service name from C<pdl.ml.mcp.v1.MCPService>.

=head2 service_name

=for ref

Return the gRPC service name.

=for usage

    my $name = $grpc->service_name;

=head2 rpc_methods

=for ref

Return the gRPC methods as a hashref of coderefs.

=for usage

    my $methods = $grpc->rpc_methods;

The names are C<Initialize>, C<ListTools>, and C<CallTool>. Each coderef takes a
payload.

=head2 handle_unary

=for ref

Handle one gRPC request and return its result.

=for usage

    my $result = $grpc->handle_unary('tools/call', { name => 'add', arguments => \%args });

Dies if the server returns an error.

=head2 register_with_grpc_server

=for ref

Add the methods to a gRPC server object.

=for usage

    $grpc->register_with_grpc_server($grpc_server);

The object needs a C<register_method> or C<add_handler> method, which gets the
full method name, such as C</pdl.ml.mcp.v1.MCPService/CallTool>, and a coderef.

=head1 COPYRIGHT AND LICENSE

Copyright (c) 2026 by Google LLC. Same terms as Perl itself.

=cut
