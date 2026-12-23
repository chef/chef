require "etc" unless defined?(::Etc)
require "fileutils" unless defined?(::FileUtils)

require_relative "target_io/support"

require_relative "target_io/dir"
require_relative "target_io/etc"
require_relative "target_io/file"
require_relative "target_io/fileutils"
require_relative "target_io/http"
require_relative "target_io/io"
require_relative "target_io/shadow"

require_relative "target_io/train_compat"

file_methods = (::File.singleton_methods - Class.singleton_methods) +
  (::TargetIO::TrainCompat::File.singleton_methods - Class.singleton_methods) +
  %i{gid group mode owner selinux_label uid}
fileutils_methods = (::FileUtils.singleton_methods - Module.singleton_methods) +
  (::TargetIO::TrainCompat::FileUtils.singleton_methods - Class.singleton_methods)
dir_methods = (::Dir.singleton_methods - Class.singleton_methods) +
  (::TargetIO::TrainCompat::Dir.singleton_methods - Class.singleton_methods)
io_methods = (::IO.singleton_methods - Class.singleton_methods) +
  (::TargetIO::TrainCompat::IO.singleton_methods - Class.singleton_methods)
etc_methods = (::Etc.singleton_methods - Module.singleton_methods) +
  (::TargetIO::TrainCompat::Etc.singleton_methods - Class.singleton_methods)
shadow_methods = if defined?(::Shadow::Passwd)
                   ::Shadow::Passwd.singleton_methods - Class.singleton_methods
                 else
                   [:getspnam]
                 end
shadow_methods += ::TargetIO::TrainCompat::Shadow::Passwd.singleton_methods - Class.singleton_methods

[
  [::TargetIO::File, file_methods],
  [::TargetIO::TrainCompat::File, file_methods],
  [::TargetIO::FileUtils, fileutils_methods],
  [::TargetIO::TrainCompat::FileUtils, fileutils_methods],
  [::TargetIO::Dir, dir_methods],
  [::TargetIO::TrainCompat::Dir, dir_methods],
  [::TargetIO::IO, io_methods],
  [::TargetIO::TrainCompat::IO, io_methods],
  [::TargetIO::Etc, etc_methods],
  [::TargetIO::TrainCompat::Etc, etc_methods],
  [::TargetIO::Shadow::Passwd, shadow_methods],
  [::TargetIO::TrainCompat::Shadow::Passwd, shadow_methods],
].each do |klass, methods|
  ::TargetIO::Support.define_dispatch_methods(klass, methods)
end
