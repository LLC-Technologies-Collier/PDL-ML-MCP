#!/usr/bin/env perl

use strict;
use warnings;
use Test::More tests => 3;

use_ok('PDL::ML::MCP::Server');
use_ok('PDL::ML::MCP::Client');
use_ok('PDL::ML::MCP::Transport::GRPC');
