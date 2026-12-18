classdef body < abram.CRenderInput
    %BODY Target body to be imaged in the scene. Container for the 
    %geometric/radiometric properties of the body and 
    %for the coordinates of the sampled sectors.

    properties
        radius
        albedo
        albedo_type
        maps       
        radiometry
        sampling
    end

    properties (Dependent)
        pGeom
        pBond
        pNorm
        pSSA
        H
    end

    properties (Hidden)
        lon_lims
        lat_lims
    end

    properties (Dependent, Hidden)
        adim
        radius_min
        radius_max
    end

    methods
        function obj = body(in)
            %BODY Construct a celestial body by providing an inputs YML
            %file or a MATLAB struct. The default body is a unit-radius
            %unit-albedo lambertian sphere.

            if nargin == 0
                warning('body:io','Initializing unit-radius unit-albedo lambertian sphere as default body')
                inputs.body.radius = 1;
                inputs.body.albedo = 1;
                inputs.body.radiometry.model = 'lambert';
            else
                % Load inputs
                switch class(in)
                    case {'char','string'}
                        if isfile(in)
                            inputs = yaml.ReadYaml(in);
                        else
                            error('body:io','YML input file not found')
                        end
                    case {'struct'}
                        inputs = in;
                        if ~isfield(in, 'body')
                            warning('body:io','Initializing unit-radius unit-albedo lambertian sphere as default body')
                            inputs.body.radius = 1;
                            inputs.body.albedo = 1;
                            inputs.body.radiometry.model = 'lambert';
                        end
                    otherwise 
                        error('body:io','Plase provide input as either a YML filepath or a MATLAB struct')
                end
            end

            % Add missing fields
            inputs.body = add_missing_field(inputs.body, 'maps');
            inputs.body.maps = add_missing_field(inputs.body.maps, {'albedo','displacement','normal','horizon','radiance','mipmap'});

            % Assign properties
            obj.radius       = extract_struct(inputs.body, 'radius');
            if isfield(inputs.body.maps.albedo, 'filename')
                obj.albedo      = extract_struct(inputs.body, 'albedo', 1);
            else
                % raise error if albedo is missing only if albedo map is
                % missing as well
                obj.albedo      = extract_struct(inputs.body, 'albedo');
            end
            obj.maps        = extract_struct(inputs.body, 'maps', []);
            obj.radiometry  = extract_struct(inputs.body, 'radiometry');
            if any(strcmp(obj.radiometry.model, {'hapke','hapke1981'}))
                albedo_type_default = 'ssa';
            else
                albedo_type_default = 'normal';
            end
            obj.albedo_type = extract_struct(inputs.body, 'albedo_type', albedo_type_default);
            obj.lon_lims  = extract_struct(inputs.body, 'lon_lims', []);
            obj.lat_lims  = extract_struct(inputs.body, 'lat_lims', []);
        end

        %% GETTERS
        function val = get.H(obj)
            % Absolute magnitude, https://cneos.jpl.nasa.gov/tools/ast_size_est.html        
            val = 5*(3.1236 - log10(2*obj.radius*0.01) - 0.5*log10(obj.pGeom));
        end

        function val = get.pGeom(obj)
            [val] = convertAlbedo(obj.albedo, obj.albedo_type, obj.radiometry.model, obj.radiometry.parameters);
        end
        
        function val = get.pNorm(obj)
            [~, val] = convertAlbedo(obj.albedo, obj.albedo_type, obj.radiometry.model, obj.radiometry.parameters);
        end

        function val = get.pBond(obj)
            [~, ~, val] = convertAlbedo(obj.albedo, obj.albedo_type, obj.radiometry.model, obj.radiometry.parameters);
        end

        function val = get.pSSA(obj)
            [~, ~, ~, val] = convertAlbedo(obj.albedo, obj.albedo_type, obj.radiometry.model, obj.radiometry.parameters);
        end

        function val = get.adim(obj)
            % Adimensionalization coefficient to improve numerical efficiency  
            val = max(obj.radius);
        end

        function val = get.radius_min(obj)
            if isempty(obj.maps.displacement.min)
                val = min(obj.radius);
            else
                val = min(obj.radius) + obj.maps.displacement.min*obj.maps.displacement.adim;
            end
        end

        function val = get.radius_max(obj)
            if isempty(obj.maps.displacement.max)
                val = max(obj.radius);
            else
                val = max(obj.radius) + obj.maps.displacement.max*obj.maps.displacement.adim;
            end
        end
        
        %% SETTERS
        function obj = set.albedo_type(obj, in)
            if any(strcmp(obj.radiometry.model, {'hapke','hapke1981'})) && ~any(strcmp(in, {'singlescattering','ssa'}))
                warning([char(in) ,' albedo is not applicable for the ',char(obj.radiometry.model),' model. The albedo type will be set to ssa. Change the reflection model, otherwise.'])
                obj.albedo_type = 'ssa';
            elseif ~any(strcmp(obj.radiometry.model, {'hapke','hapke1981'})) && any(strcmp(in, {'singlescattering','ssa'}))
                warning([char(in) ,' albedo is not applicable for the ',char(obj.radiometry.model),' model. The albedo type will be set to normal. Change the reflection model, otherwise.'])
                obj.albedo_type = 'normal';
            else
                obj.albedo_type = in;
            end
        end
        
        function obj = set.radiometry(obj, in)
            obj.radiometry.model = extract_struct(in, 'model','lambert',true);
            obj.radiometry.roughness = extract_struct(in, 'roughness', 0.5);
            obj.radiometry.shininess = extract_struct(in, 'shininess', 1);
            obj.radiometry.weight_lambert = extract_struct(in, 'weight_lambert', 0.5);
            obj.radiometry.weight_specular = extract_struct(in, 'weight_specular', 0.5);
            obj.radiometry.parameters = extract_struct(in, 'parameters', [0.25, 0.3, 0, 1, 2.2, 0.07, 0.4, 0]);
            obj.radiometry.type = extract_struct(in, 'type', []);
        end

        function obj = set.maps(obj, in)
            f = fields(in);
            for ix = 1:length(f)
                obj.maps.(f{ix}).filename = extract_struct(in.(f{ix}), 'filename',[]);
                obj.maps.(f{ix}).label = [];
                obj.maps.(f{ix}).F = extract_struct(in.(f{ix}), 'F',[]);
                obj.maps.(f{ix}).dimension = extract_struct(in.(f{ix}), 'dimension',[]);
                obj.maps.(f{ix}).depth = extract_struct(in.(f{ix}), 'depth',1);
                obj.maps.(f{ix}).encoding = extract_struct(in.(f{ix}), 'encoding','linear');
                obj.maps.(f{ix}).scale = extract_struct(in.(f{ix}), 'scale',[]);
                obj.maps.(f{ix}).gamma = extract_struct(in.(f{ix}), 'gamma',[]);
                obj.maps.(f{ix}).shift = extract_struct(in.(f{ix}), 'shift',[]);
                obj.maps.(f{ix}).mean = extract_struct(in.(f{ix}), 'mean',[]);
                obj.maps.(f{ix}).domain = extract_struct(in.(f{ix}), 'domain',[]);
                obj.maps.(f{ix}).frame = extract_struct(in.(f{ix}), 'frame','local');
                obj.maps.(f{ix}).limits = extract_struct(in.(f{ix}), 'limits',[-pi, pi; -pi/2, pi/2]);
                obj.maps.(f{ix}).min = extract_struct(in.(f{ix}), 'min',[]);
                obj.maps.(f{ix}).max = extract_struct(in.(f{ix}), 'max',[]);
                obj.maps.(f{ix}).adim = extract_struct(in.(f{ix}), 'adim',[]);
                obj.maps.(f{ix}).lambda_min = extract_struct(in.(f{ix}), 'lambda_min',[]);
                obj.maps.(f{ix}).lambda_mid = extract_struct(in.(f{ix}), 'lambda_mid',[]);
                obj.maps.(f{ix}).lambda_max = extract_struct(in.(f{ix}), 'lambda_max',[]);
                obj.maps.(f{ix}).res_lonlat = extract_struct(in.(f{ix}), 'res_lonlat',[0 0]);
            end
        end

        function obj = setRadiometryParameters(obj, spectrum)
            %SETRADIOMETRYPARAMETERS Integrate the radiance of the light using a
            %given spectrum
            
            if isempty(obj.radiometry.type)
                % Do nothing
                return
            else
                switch obj.radiometry.type
                    case 'moon'
                        hapkeParams = getMedianHapkeParamsAtSpectrum(spectrum, 'moon', 'linear', 'nearest', false);
                        if ~strcmp(obj.radiometry.model,'hapke') || ~strcmp(obj.albedo_type,'ssa')
                            warning('The radiometry type "moon" was selected. The reflection model will be overwritten to "hapke" and the albedo type to "ssa".')
                        end
                        obj.radiometry.model = 'hapke';
                        obj.albedo = hapkeParams(1);
                        obj.radiometry.parameters = hapkeParams(2:end); % exlude SSA
                        obj.albedo_type = 'ssa';
                end
            end

        end

    end

end
